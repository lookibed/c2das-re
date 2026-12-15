options gen2
options indenting = 4

module pp_expand public

require strings
require daslib/strings_boost
require math
require pp_directives public

//! A token list the expander rescans: a macro's replacement, a pushed-back token, an argument
//! being pre-expanded or a directive's line. `macro` (an index of `Preprocessor.macros`, -1 for
//! none) is disabled while the context is on the stack; reading past the end of a `barrier`
//! context is the end of the input, not a read of the context below.
struct PpContext {
    toks : array<PpOutToken>
    pos : int
    macro : int
    barrier : bool
}

//! The arguments of one function-like call, a slot per nesting depth, reused: argument `i` is
//! `raw[raw_at[i] .. raw_at[i + 1])` as written and `exp[exp_at[i].x .. exp_at[i].y)` macro-expanded,
//! `exp_at[i].x` -1 until it is asked for; `elided` when the call wrote no variadic argument;
//! `dirs[i]` the directive lines read when argument `i` began, a last entry when the call ended;
//! `ends[i]` the `,` or `)` that ends argument `i`.
struct PpInvocation {
    raw : array<PpOutToken>
    raw_at : array<int>
    ends : array<PpOutToken>
    dirs : array<int>
    exp : array<PpOutToken>
    exp_at : array<int2>
    elided : bool
}

//! A name the preprocessor itself answers.
enum PpBuiltin {
    none
    file
    line
    counter
    date
    time
    timestamp
    include_level
    base_file
    file_name
    pragma
    evaluated       //!< clang's `__has_*` family and the like: the `#if` evaluator's, handed out as a name
    flt_eval_method //!< `__FLT_EVAL_METHOD__`: the target's evaluation method, 0 on every target the reader takes
}

//! How a function-like macro's call ended: replaced, refused with clang's error, or unterminated.
enum private PpCallRead {
    expanded
    refused
    unterminated
}

//! How a `_Pragma` read ended: done (or kept for the rescan, the operand given back), a token to
//! hand out in its place, or the end of the input.
enum private PragmaRead {
    done
    token
    end
}

//! The kind of the placemarker of an empty operand of `##` (C11 6.10.3.3p2), never handed out.
let private PLACEMARKER = -1

//! The macro expansion of `ARCHITECTURE_EXPAND.md` over the directive layer: the context
//! stack, the macros it disables, and the state of a read in progress.
class PpExpander : PpExpansion {
    ctx : array<PpContext>
    spare : array<array<PpOutToken>>
    inv : array<PpInvocation>
    depth : int                         //!< the invocation slots in use
    disabled : array<int>               //!< per macro index: the contexts on the stack expanding it
    ahead : PpOutToken                  //!< a source token read past and given back
    has_ahead : bool
    lparen : PpOutToken                 //!< the `(` of the call `next_is_lparen` found last
    carry_bol : bool                    //!< an empty expansion's place, given to the next token
    carry_space : bool
    condition : bool                    //!< expanding an `#if` line: `defined`'s operand stays
    defined_state : int                 //!< 1 after `defined`, 2 after `defined (`; 3 after `__has_include`, 4 after its `(`, 5 in its `< ... >`; 6 after a query whose operand stays, 7 in its `( ... )`
    pre_expanding : int                 //!< the arguments being macro-expanded (C11 6.10.3.1): a `_Pragma` read then is done at the rescan
    va_opt : int                        //!< the `__VA_OPT__` contents being replaced, outside an argument being macro-expanded: an empty argument there is a placemarker
    counter : int
    epoch : int64                       //!< the seconds since 1970 `__DATE__`, `__TIME__` and `__TIMESTAMP__` show, in UTC
    scratch : PpLexer                   //!< re-lexes a pasted spelling and a `_Pragma` operand
    builtin_of : table<int; PpBuiltin>
    builtin_all : table<int; PpBuiltin>    //!< every builtin name, an `#undef` of one notwithstanding
    arg_call : int                      //!< the call whose argument `arg_k` is being macro-expanded, -1 for none
    arg_k : int
    in_line : int                       //!< the directive lines being expanded
    annotating : int                    //!< a pragma's operands are being pulled: an inner pack or STDC `_Pragma` is one annotation token
    pull_ended : bool                   //!< the operands pulled reached the line's end
    pull_last_macro : bool              //!< the last operand pulled came from a macro or is an annotation
    pull_bases : array<int>             //!< per operand read open, the index of its barrier context; a pragma's run while another's operands are pulled the inner one
    macro_pragma : bool                 //!< the `_Pragma` being done came from a macro's expansion

    def override next_token(var pp : Preprocessor) : bool {
        while (!empty(self.ctx) && !self.ctx[length(self.ctx) - 1].barrier
                && self.ctx[length(self.ctx) - 1].pos >= length(self.ctx[length(self.ctx) - 1].toks)) {
            pop_context(self)
        }
        if (empty(self.ctx) && self.depth == 0 && !self.has_ahead) {
            self.text |> clear()
        }
        var t : PpOutToken
        return false if (!next_expanded(self, pp, t))
        pp.tok = t
        return true
    }

    def override expand_line(var pp : Preprocessor; condition : bool) : void {
        expand_held_line(self, pp, condition)
    }

    def override macro_changed(var pp : Preprocessor; name : PpToken; undef : bool) : void {
        builtin_changed(self, pp, name, undef)
    }
    def override is_builtin(pp : Preprocessor; sym : int) : bool => key_exists(builtin_of, sym)

    def override restore_builtin(sym : int) : void {
        builtin_of[sym] = builtin_all?[sym] ?? PpBuiltin.none
    }

    def override operands_open(var pp : Preprocessor; from : int) : void {
        open_operands(self, pp, from)
    }
    def override operands_pull(var pp : Preprocessor) : bool => pull_operand(self, pp, false)
    def override operands_pull_raw(var pp : Preprocessor) : bool => pull_operand(self, pp, true)
    def override operands_hand_on() : void {
        pull_last_macro = true
    }
    def override operands_close(var pp : Preprocessor; eod : PpHeld) : void {
        close_operands(self, pp, eod)
    }
}

//! the place of the name of the call at the top of `call`'s `parent` links: where the source, or an
//! argument written there, uses the macro whose body brought a token of `call`
[arch(at="ARCHITECTURE_EXPAND.md#pp-places")]
def private use_place(pp : Preprocessor; call : int) : PpPlace {
    var top = call
    while (pp.expansion.calls[top].parent >= 0) {
        top = pp.expansion.calls[top].parent
    }
    let name & = unsafe(pp.expansion.calls[top].name)
    return PpPlace(file = name.file, offset = name.offset, line = name.line, col = name.col)
}

//! the call whose body wrote the argument token `t`, spelled in a body or made by a `#` or a `##`: a
//! call made while the argument it was first copied from was macro-expanded whose macro's body
//! holds it - or, for a made token, whose call spans it, a `##` keeping a written operand's place -
//! else the call that argument was written in the body of, else the argument's own call
[arch(at="ARCHITECTURE_EXPAND.md#pp-places")]
def private body_of_copy(pp : Preprocessor; t : PpOutToken) : int {
    var first = t.copy
    while (pp.expansion.copies[first].outer != 0) {
        first = pp.expansion.copies[first].outer
    }
    let c0 = pp.expansion.copies[first].call
    var c = length(pp.expansion.calls) - 1
    while (c > c0) {
        let call & = unsafe(pp.expansion.calls[c])
        if (call.arg_of == c0) {
            let m & = unsafe(pp.macros[call.macro])
            let in_body = (m.count > 0 && pp.macro_body[m.first].file == t.tok.file && pp.macro_body[m.first].offset <= t.tok.offset
                    && t.tok.offset <= pp.macro_body[m.first + m.count - 1].offset)
            let spans = (t.made && call.name.file == t.tok.file && call.name.offset <= t.tok.offset
                    && (t.tok.line < call.end_line || (t.tok.line == call.end_line && t.tok.col <= call.end_col)))
            return c if (in_body || spans)
        }
        c--
    }
    let parent = pp.expansion.calls[c0].parent
    return parent >= 0 ? parent : c0
}

//! where clang shows a diagnostic at the handed-out token `t` (its `getFileLoc`): its own place for a
//! token of the source or an argument's token written there, else the use of the macro whose body
//! wrote it (`use_place`), `t`'s own place kept as `spelling`
[arch(at="ARCHITECTURE_EXPAND.md#pp-places")]
def pp_diag_place(pp : Preprocessor; t : PpOutToken) : PpDiagnostic {
    var d = PpDiagnostic(file = t.tok.file, offset = t.tok.offset, line = t.tok.line, col = t.tok.col, pname = t.pname, pline = t.pline)
    return d if (t.call < 0)
    var call = t.call
    if (t.copy != 0) {
        if (t.spelled != PpSpelled.body && !t.made) {
            d.pname = pp.state.pname
            d.pline = uint(t.tok.line) + pp.state.line_delta
            return d
        }
        call = body_of_copy(pp, t)
    }
    let use = use_place(pp, call)
    d.spelling = PpPlace(file = t.tok.file, offset = t.tok.offset, line = t.tok.line, col = t.tok.col)
    d.file = use.file
    d.offset = use.offset
    d.line = use.line
    d.col = use.col
    d.pname = pp.expansion.calls[call].pname
    d.pline = pp.expansion.calls[call].pline
    return d
}

def private diag(var pp : Preprocessor; severity : PpSeverity; t : PpOutToken; what : string) {
    var d = pp_diag_place(pp, t)
    d.severity = severity
    d.what = what
    d.raised = pp_reader_place(pp.lx)
    pp_add_diag(pp, d)
}

//! where the reader stands (`pp_reader_place`); at the end of a file whose last byte is a newline,
//! that newline (a `\r\n` its `\r`), where clang places its end of file
def private end_place(pp : Preprocessor) : PpPlace {
    var at = pp_reader_place(pp.lx)
    return at if (pp.lx.tok.kind != int(PpTok.EOF) || !empty(pp.lx.splices))
    let data = pp_buffer_data(pp.lx)
    var end = at.offset
    if (end > 0 && int(unsafe(data[end - 1])) == '\n') {
        end--
        if (end > 0 && int(unsafe(data[end - 1])) == '\r') {
            end--
        }
        var start = end
        while (start > 0 && int(unsafe(data[start - 1])) != '\n') {
            start--
        }
        at = PpPlace(file = at.file, offset = end, line = at.line - 1, col = end - start + 1)
    }
    return at
}

//! a diagnostic where the reader stands (`end_place`), where clang places what the end of the
//! input - a barrier's or the unit's - cut off
[arch(at="ARCHITECTURE_PP.md#pp-diags")]
def private diag_at_reader(var pp : Preprocessor; severity : PpSeverity; what : string) {
    let at = end_place(pp)
    pp_add_diag(pp, PpDiagnostic(severity = severity, file = at.file, offset = at.offset, line = at.line, col = at.col,
                                 pname = pp.state.pname, pline = uint(at.line) + pp.state.line_delta, what = what, raised = at))
}

//! a diagnostic at the body token `at` of `call`'s replacement while it is built, placed at the
//! call's use (`use_place`)
[arch(at="ARCHITECTURE_EXPAND.md#pp-places")]
def private diag_in_body(var pp : Preprocessor; severity : PpSeverity; call : int; at : PpHeld; what : string) {
    let use = use_place(pp, call)
    pp_add_diag(pp, PpDiagnostic(severity = severity, file = use.file, offset = use.offset, line = use.line, col = use.col,
                                 pname = pp.expansion.calls[call].pname, pline = pp.expansion.calls[call].pline, what = what,
                                 raised = pp_reader_place(pp.lx), spelling = PpPlace(file = at.file, offset = at.offset, line = at.line, col = at.col)))
}

// Spellings

//! the bytes of `t`'s spelling appended to `dst`
def private put_spelling(ex : PpExpander; var pp : Preprocessor; t : PpOutToken; var dst : array<uint8>) {
    if (t.spelled == PpSpelled.source) {
        let data = pp_buffer_data(pp, t.buffer)
        dst |> reserve(length(dst) + t.len)
        for (i in range(t.at, t.at + t.len)) {
            dst |> push(unsafe(data[i]))
        }
    } elif (t.spelled == PpSpelled.body) {
        dst |> reserve(length(dst) + t.len)
        for (i in range(t.at, t.at + t.len)) {
            dst |> push(pp.macro_text[i])
        }
    } elif (t.spelled == PpSpelled.scratch) {
        dst |> reserve(length(dst) + t.len)
        for (i in range(t.at, t.at + t.len)) {
            dst |> push(ex.text[i])
        }
    } else {
        peek_data(pp_name(pp, t.tok.sym)) $(chars) {
            for (c in chars) {
                dst |> push(c)
            }
        }
    }
}

//! a token of kind `kind` spelled by the text pool from `at` to its end, at the place of `place`
def private pooled_token(ex : PpExpander; kind, at : int; place : PpOutToken) : PpOutToken {
    var t = place
    t.tok.kind = kind
    t.tok.sym = -1
    t.painted = false
    t.spelled = PpSpelled.scratch
    t.at = at
    t.len = length(ex.text) - at
    return t
}

// The context stack

def private buffer(var ex : PpExpander) : array<PpOutToken> {
    var b : array<PpOutToken>
    if (!empty(ex.spare)) {
        b <- ex.spare[length(ex.spare) - 1]
        ex.spare |> pop()
    }
    return <- b
}

def private recycle(var ex : PpExpander; var b : array<PpOutToken>) {
    b |> clear()
    ex.spare |> emplace(b)
}

def private disabled(ex : PpExpander; m : int) : bool => m < length(ex.disabled) && ex.disabled[m] > 0

def private push_context(var ex : PpExpander; var toks : array<PpOutToken>; macro : int; barrier : bool) {
    if (macro >= 0) {
        if (macro >= length(ex.disabled)) {
            ex.disabled |> resize(macro + 1)
        }
        ex.disabled[macro]++
    }
    ex.ctx |> emplace(PpContext(toks <- toks, macro = macro, barrier = barrier))
}

//! the top context removed and its macro enabled again
[arch(at="ARCHITECTURE_EXPAND.md#pp-context")]
def private pop_context(var ex : PpExpander) {
    let top = length(ex.ctx) - 1
    if (ex.ctx[top].macro >= 0) {
        ex.disabled[ex.ctx[top].macro]--
    }
    var toks <- ex.ctx[top].toks
    ex.ctx |> pop()
    recycle(ex, toks)
}

//! the next token, unexpanded: of the top context, past the end of exhausted contexts (each popped,
//! its macro enabled again), else of the source - first of the context a directive read on the way
//! left, the rest of a pragma's line clang's parser meets; the index of the context it came from, -1
//! for the source, -2 at a barrier's end or the end of the unit
[arch(at="ARCHITECTURE_EXPAND.md#pp-context")]
def private read_raw(var ex : PpExpander; var pp : Preprocessor; var t : PpOutToken) : int {
    while (!empty(ex.ctx)) {
        let top = length(ex.ctx) - 1
        if (ex.ctx[top].pos < length(ex.ctx[top].toks)) {
            t = ex.ctx[top].toks[ex.ctx[top].pos]
            ex.ctx[top].pos++
            return top
        }
        return -2 if (ex.ctx[top].barrier)
        pop_context(ex)
    }
    if (ex.has_ahead) {
        ex.has_ahead = false
        t = ex.ahead
        return -1
    }
    if (!pp_next_directive_token(pp)) {
        return -2 if (empty(ex.ctx))
        return read_raw(ex, pp, t)
    }
    t = pp.tok
    if (!empty(ex.ctx)) {
        ex.ahead = t
        ex.has_ahead = true
        return read_raw(ex, pp, t)
    }
    return -1
}

//! whether a `(` comes next, read past when it does; any other token, or one of the source read past a
//! directive line, is given back
[arch(at="ARCHITECTURE_EXPAND.md#pp-context")]
def private next_is_lparen(var ex : PpExpander; var pp : Preprocessor) : bool {
    var n : PpOutToken
    let directives = pp.directives_read
    let from = read_raw(ex, pp, n)
    return false if (from == -2)
    if (n.tok.kind == int(PpTok.LPAREN) && (from >= 0 || pp.directives_read == directives)) {
        ex.lparen = n
        return true
    }
    if (from >= 0) {
        ex.ctx[from].pos--
    } else {
        ex.ahead = n
        ex.has_ahead = true
    }
    return false
}

// Reading with expansion

//! Read the next fully expanded token into `t`; false at a barrier's end or the end of the unit.
[arch(at="ARCHITECTURE_EXPAND.md#pp-context")]
def private next_expanded(var ex : PpExpander; var pp : Preprocessor; var t : PpOutToken) : bool {
    while (true) {
        let from = read_raw(ex, pp, t)
        if (from == -2) {
            ex.carry_bol = false
            ex.carry_space = false
            return false
        }
        if (ex.carry_bol || ex.carry_space) {
            t.tok.at_bol = t.tok.at_bol || ex.carry_bol
            t.tok.has_space = t.tok.has_space || ex.carry_space
            ex.carry_bol = false
            ex.carry_space = false
        }
        return true if ((ex.condition && defined_operand(ex, pp, t)) || t.tok.kind != int(PpTok.IDENTIFIER) || t.painted)
        let m = pp.macro_of?[t.tok.sym] ?? -1
        if (m < 0) {
            let builtin = ex.builtin_of?[t.tok.sym] ?? PpBuiltin.none
            return true if (builtin == PpBuiltin.none || (builtin == PpBuiltin.evaluated && ex.in_line > 0))
            if (builtin == PpBuiltin.evaluated) {
                return true if (text_query(ex, pp, t))
                continue
            }
            if (builtin == PpBuiltin.pragma) {
                let done = do_pragma_operator(ex, pp, t)
                return done == PragmaRead.token if (done != PragmaRead.done)
                continue
            }
            if (builtin == PpBuiltin.flt_eval_method && !pp.print_view && !empty(pp.fp_eval_scopes)) {
                diag(pp, PpSeverity.error, t, "'__FLT_EVAL_METHOD__' cannot be expanded inside a scope containing '#pragma clang fp eval_method'")
            }
            t = builtin_token(ex, pp, builtin, t)
            return true
        }
        if (disabled(ex, m)) {
            t.painted = true
            return true
        }
        if (pp.macros[m].function_like) {
            return true if (!next_is_lparen(ex, pp))
            let called = call_function_like(ex, pp, m, t)
            return true if (called == PpCallRead.refused)
            continue
        }
        expand_macro(ex, pp, m, t, -1, t)
    }
    return false
}

//! whether a `>` comes later in the context the `<` of an include query's operand was read from: clang
//! lexes `< ... >` as a header name only when its `>` stands on the line, and else reads the tokens
//! after the `<` with expansion up to a `>`. On the directive line itself a `>>`, `>=` or `>>=`
//! closes it too, split into its `>` and the rest
[arch(at="ARCHITECTURE_EVAL.md#pp-header-name-split")]
def private closed_ahead(var ex : PpExpander) : bool {
    return false if (empty(ex.ctx))
    let top = length(ex.ctx) - 1
    let on_line = ex.ctx[top].macro < 0 && ex.ctx[top].barrier
    for (i in range(ex.ctx[top].pos, length(ex.ctx[top].toks))) {
        let rest = pp_header_name_rest(ex.ctx[top].toks[i].tok.kind)
        return true if (rest == 0)
        if (on_line && rest > 0) {
            split_greater(ex.ctx[top].toks, i, rest)
            return true
        }
    }
    return false
}

//! token `i`, a `>>`, `>=` or `>>=`, split into a `>` and the rest after it, of kind `rest_kind`
[arch(at="ARCHITECTURE_EVAL.md#pp-header-name-split")]
def private split_greater(var toks : array<PpOutToken>; i, rest_kind : int) {
    var rest = toks[i]
    rest.tok.kind = rest_kind
    rest.tok.offset++
    rest.tok.len--
    rest.tok.col++
    rest.tok.has_space = false
    rest.tok.at_bol = false
    rest.at++
    rest.len--
    toks[i].tok.kind = int(PpTok.GREATER)
    toks[i].tok.len = 1
    toks[i].len = 1
    toks |> push(rest, i + 1)
}

//! in an `#if` line, `defined X`, `defined ( X )` and the `< ... >` of `__has_include ( < ... > )`
//! and `__has_include_next`: whether `t` is `defined` or a part of an operand that is not expanded
[arch(at="ARCHITECTURE_EXPAND.md#pp-expand-line")]
def private defined_operand(var ex : PpExpander; pp : Preprocessor; t : PpOutToken) : bool {
    let kind = t.tok.kind
    if (ex.defined_state == 1) {
        ex.defined_state = kind == int(PpTok.LPAREN) ? 2 : 0
        return true
    }
    if (ex.defined_state == 2) {
        ex.defined_state = 0
        return true
    }
    if (ex.defined_state == 3 || ex.defined_state == 4) {
        let opens = ex.defined_state == 3 ? kind == int(PpTok.LPAREN) : kind == int(PpTok.LESS) && closed_ahead(ex)
        ex.defined_state = opens ? ex.defined_state + 1 : 0
        return opens
    }
    if (ex.defined_state == 5) {
        ex.defined_state = kind == int(PpTok.GREATER) ? 0 : 5
        return true
    }
    if (ex.defined_state == 6) {
        ex.defined_state = kind == int(PpTok.LPAREN) ? 7 : 0
        return kind == int(PpTok.LPAREN)
    }
    if (ex.defined_state == 7) {
        ex.defined_state = kind == int(PpTok.RPAREN) ? 0 : 7
        return true
    }
    return false if (kind != int(PpTok.IDENTIFIER))
    if (t.tok.sym == pp.sym_defined) {
        ex.defined_state = 1
        return true
    }
    if (t.tok.sym == pp.sym_has_include || t.tok.sym == pp.sym_has_include_next || t.tok.sym == pp.sym_has_embed) {
        ex.defined_state = 3
        return true
    }
    if (key_exists(pp.unexpanded_query, t.tok.sym)) {
        ex.defined_state = 6
        return true
    }
    return false
}

// Calls

//! the arguments of a call of `m` after its `(`, into the invocation slot `d`, up to the matching
//! `)` read into `rparen`; false at the end of the input first. A name of a macro disabled when it
//! is read is painted (C11 6.10.3.4p2): reading on can leave that macro's context.
[arch(at="ARCHITECTURE_EXPAND.md#pp-calls")]
def private collect_args(var ex : PpExpander; var pp : Preprocessor; m, d : int; var rparen : PpOutToken) : bool {
    pp.in_macro_args++
    let done = collect_args_in(ex, pp, m, d, rparen)
    pp.in_macro_args--
    return done
}

// `collect_args` with `pp.in_macro_args` raised: the directives clang refuses there are errors
[arch(at="ARCHITECTURE_EVAL_EMBED.md#pp-directives-in-args")]
def private collect_args_in(var ex : PpExpander; var pp : Preprocessor; m, d : int; var rparen : PpOutToken) : bool {
    ex.inv[d].raw |> clear()
    ex.inv[d].raw_at |> clear()
    ex.inv[d].ends |> clear()
    ex.inv[d].exp |> clear()
    ex.inv[d].exp_at |> clear()
    ex.inv[d].dirs |> clear()
    ex.inv[d].raw_at |> push(0)
    ex.inv[d].dirs |> push(pp.directives_read)
    let nparams = length(pp.macros[m].params)
    let variadic = pp.macros[m].variadic
    var nest = 0
    var t : PpOutToken
    while (true) {
        return false if (read_raw(ex, pp, t) == -2)
        if (t.tok.at_bol) {
            t.tok.at_bol = false
            t.tok.has_space = true
        }
        let kind = t.tok.kind
        if (kind == int(PpTok.IDENTIFIER) && !t.painted) {
            let named = pp.macro_of?[t.tok.sym] ?? -1
            t.painted = named >= 0 && disabled(ex, named)
        }
        if (kind == int(PpTok.LPAREN)) {
            nest++
        } elif (kind == int(PpTok.RPAREN)) {
            if (nest == 0) {
                rparen = t
                ex.inv[d].ends |> push(t)
                ex.inv[d].raw_at |> push(length(ex.inv[d].raw))
                ex.inv[d].dirs |> push(pp.directives_read)
                return true
            }
            nest--
        } elif (kind == int(PpTok.COMMA) && nest == 0 && !(variadic && length(ex.inv[d].raw_at) >= nparams)) {
            ex.inv[d].ends |> push(t)
            ex.inv[d].raw_at |> push(length(ex.inv[d].raw))
            ex.inv[d].dirs |> push(pp.directives_read)
            continue
        }
        ex.inv[d].raw |> push(t)
    }
    return false
}

// where clang places "too many arguments": the first token of argument `j` of slot `d`, the
// first one past the parameters, or the `(` or `,` before it when it is empty
def private first_extra_argument(ex : PpExpander; d, j : int; lparen : PpOutToken) : PpOutToken {
    let at = ex.inv[d].raw_at[j]
    return at < ex.inv[d].raw_at[j + 1] ? ex.inv[d].raw[at] : j == 0 ? lparen : ex.inv[d].ends[j - 1]
}

//! whether the arguments of slot `d` fit `m` (C11 6.10.3p4 and p12, clang's GNU reading): a
//! missing variadic argument is an empty one, marked elided; false with clang's error, too many at
//! the first argument past the parameters and too few at the `)`, as clang places them
[arch(at="ARCHITECTURE_EXPAND.md#pp-calls")]
def private arguments_fit(var ex : PpExpander; var pp : Preprocessor; m, d : int; lparen : PpOutToken) : bool {
    let nparams = length(pp.macros[m].params)
    var k = length(ex.inv[d].raw_at) - 1
    let empty_call = k == 1 && ex.inv[d].raw_at[1] == 0
    let too_few = "too few arguments provided to function-like macro invocation"
    ex.inv[d].elided = false
    if (nparams == 0) {
        if (!empty_call) {
            diag(pp, PpSeverity.error, first_extra_argument(ex, d, 0, lparen), "too many arguments provided to function-like macro invocation")
            return false
        }
        ex.inv[d].raw_at |> resize(1)
        k = 0
    } elif (pp.macros[m].variadic) {
        let named = nparams - 1
        if (k < named) {
            diag(pp, PpSeverity.error, ex.inv[d].ends[k - 1], too_few)
            return false
        }
        if (k == named) {
            ex.inv[d].raw_at |> push(length(ex.inv[d].raw))
            k++
            ex.inv[d].elided = true
        } elif (named == 0 && empty_call) {
            ex.inv[d].elided = true
        }
    } elif (k > nparams) {
        diag(pp, PpSeverity.error, first_extra_argument(ex, d, nparams, lparen), "too many arguments provided to function-like macro invocation")
        return false
    } elif (k < nparams) {
        diag(pp, PpSeverity.error, ex.inv[d].ends[k - 1], too_few)
        return false
    }
    ex.inv[d].exp_at |> resize(k)
    for (i in range(k)) {
        ex.inv[d].exp_at[i] = int2(-1, -1)
    }
    return true
}

//! a call of the function-like `m` whose name `name` is read and whose `(` is next: its arguments
//! collected and the replacement pushed; on clang's error the name is handed out as it is
//! (`refused`), or with the call at the end of the input nothing is (`unterminated`)
[arch(at="ARCHITECTURE_EXPAND.md#pp-calls")]
def private call_function_like(var ex : PpExpander; var pp : Preprocessor; m : int; name : PpOutToken) : PpCallRead {
    let lparen = ex.lparen
    let d = ex.depth
    if (d >= length(ex.inv)) {
        ex.inv |> resize(d + 1)
    }
    ex.depth++
    var rparen : PpOutToken
    var read = PpCallRead.expanded
    if (!collect_args(ex, pp, m, d, rparen)) {
        diag(pp, PpSeverity.error, name, "unterminated function-like macro invocation")
        read = PpCallRead.unterminated
    } elif (!arguments_fit(ex, pp, m, d, lparen)) {
        read = PpCallRead.refused
    } else {
        expand_macro(ex, pp, m, name, d, rparen)
    }
    ex.depth--
    return read
}

//! the call of `m` recorded: its name, the outermost name's presumed place, the presumed line and
//! the physical place of `last` (the `)`, or the name) - of the call it came from, when it came
//! from one -, the call whose argument is being expanded, the outermost call, and the arguments of
//! slot `d` (none when -1) with where each one's text as written lies
[arch(at="ARCHITECTURE_EXPAND.md#pp-record")]
def private record_call(var ex : PpExpander; var pp : Preprocessor; m, d : int; name, last : PpOutToken) : int {
    let outer = name.call >= 0
    let from_call = last.call >= 0
    let index = length(ex.calls)
    let top = ex.arg_call >= 0 ? ex.calls[ex.arg_call].outer : outer ? ex.calls[name.call].outer : index
    var call = PpCall(macro = m, name = name.tok, parent = name.call, pline = outer ? ex.calls[name.call].pline : name.pline,
                      pname = outer ? ex.calls[name.call].pname : name.pname,
                      end_pline = from_call ? ex.calls[last.call].end_pline : last.pline,
                      end_line = from_call ? ex.calls[last.call].end_line : last.tok.line,
                      end_col = from_call ? ex.calls[last.call].end_col : last.tok.col, first_arg = length(ex.call_args),
                      arg_of = ex.arg_call, arg_k = ex.arg_call >= 0 ? ex.arg_k : -1, outer = top, in_line = ex.in_line > 0)
    if (d >= 0) {
        call.arg_count = length(ex.inv[d].raw_at) - 1
        let written = written_in_body(pp, name, last)
        let split = written.x >= 0 ? body_args(pp, m, written.x, written.y, call.arg_count, ex.inv[d].elided) : 0
        var body_at = written.x
        for (i in range(call.arg_count)) {
            var arg = PpCallArg(file = -1, from = -1, to = -1)
            if (split > 0 && body_at <= written.y) {
                let hi = body_arg_end(pp, m, body_at, written.y, i)
                if (hi > body_at) {
                    arg.text = PpArgText.body
                    arg.at = body_at
                    arg.len = hi - body_at
                }
                body_at = hi + 1
            }
            arg_written(ex, pp, d, i, split == 0, arg)
            ex.call_args |> push(arg)  // nolint:PERF006 - an exact reserve per call reallocates the record every call
        }
    }
    ex.calls |> push(call)
    return index
}

//! the body indices of the `(` after `name` and of `last`, when the call is written in one
//! `#define`: both are tokens of the body of the macro whose replacement they come from, and the
//! `(` closes at `last`; (-1, -1) otherwise
def private written_in_body(pp : Preprocessor; name, last : PpOutToken) : int2 {
    return int2(-1, -1) if (name.spelled != PpSpelled.body || last.spelled != PpSpelled.body || name.call < 0 || last.call != name.call)
    let caller & = unsafe(pp.macros[pp.expansion.calls[name.call].macro])
    let lo = caller.first
    let hi = caller.first + caller.count
    let at_name = body_index(pp, lo, hi, name.at)
    let at_last = body_index(pp, lo, hi, last.at)
    return int2(-1, -1) if (at_name < 0 || at_last <= at_name + 1 || pp.macro_body[at_name + 1].kind != int(PpTok.LPAREN) || closing_paren(pp, at_name + 1, hi) != at_last)
    return int2(at_name + 2, at_last)
}

//! the index in `lo .. hi` of the body token spelled at byte `at` of the body pool, -1 for none
def private body_index(pp : Preprocessor; lo, hi, at : int) : int {
    var a = lo
    var b = hi
    while (a < b) {
        let mid = (a + b) / 2
        if (pp.macro_body[mid].at < at) {
            a = mid + 1
        } else {
            b = mid
        }
    }
    return a < hi && pp.macro_body[a].at == at ? a : -1
}

//! the end of argument `i` of a call of `m` written as body tokens from `from` to `close` (its `)`):
//! the index of its comma, or `close`
def private body_arg_end(pp : Preprocessor; m, from, close, i : int) : int {
    let nparams = length(pp.macros[m].params)
    let variadic = pp.macros[m].variadic
    var nest = 0
    for (j in range(from, close)) {
        let kind = pp.macro_body[j].kind
        if (kind == int(PpTok.LPAREN)) {
            nest++
        } elif (kind == int(PpTok.RPAREN)) {
            nest--
        } elif (kind == int(PpTok.COMMA) && nest == 0 && !(variadic && i >= nparams - 1)) {
            return j
        }
    }
    return close
}

//! the arguments the body tokens `from .. close` split into as `collect_args` splits a call of `m`,
//! when they are `count` as read (an elided variadic one not written); 0 otherwise
def private body_args(pp : Preprocessor; m, from, close, count : int; elided : bool) : int {
    var n = 0
    var at = from
    while (true) {
        let hi = body_arg_end(pp, m, at, close, n)
        n++
        break if (hi >= close)
        at = hi + 1
    }
    if (from == close && empty(pp.macros[m].params)) {
        n = 0
    }
    return n == count || (elided && n == count - 1) ? n : 0
}

//! where argument `i` of slot `d` is written, into `arg`: its file span when its first and last
//! tokens are of one file in order (the record's span); when `spell` - it is no stretch of a
//! `#define` - one stretch of a file buffer with no directive in it nor in the argument it is read
//! in (`arg_call`), else its tokens' spellings joined into the `arg_text` pool, a blank where a
//! token has space
[arch(at="ARCHITECTURE_EXPAND.md#pp-record")]
def private arg_written(var ex : PpExpander; var pp : Preprocessor; d, i : int; spell : bool; var arg : PpCallArg) {
    let lo = ex.inv[d].raw_at[i]
    let hi = ex.inv[d].raw_at[i + 1]
    return if (hi <= lo)
    let first & = unsafe(ex.inv[d].raw[lo])
    let last & = unsafe(ex.inv[d].raw[hi - 1])
    if (first.call < 0 && last.call < 0 && first.tok.file == last.tok.file && last.tok.offset >= first.tok.offset) {
        arg.file = first.tok.file
        arg.from = first.tok.offset
        arg.to = last.tok.offset + last.tok.len
    }
    return if (!spell)
    let enclosing_stretch = ex.arg_call < 0 || ex.call_args[ex.calls[ex.arg_call].first_arg + ex.arg_k].text == PpArgText.source
    let one_stretch = (enclosing_stretch && first.spelled == PpSpelled.source && last.spelled == PpSpelled.source && first.call < 0 && last.call < 0
        && first.buffer == last.buffer && last.at >= first.at && i + 1 < length(ex.inv[d].dirs) && ex.inv[d].dirs[i] == ex.inv[d].dirs[i + 1])
    if (one_stretch) {
        arg.text = PpArgText.source
        arg.buffer = first.buffer
        arg.at = first.at
        arg.len = last.at + last.len - first.at
        return
    }
    arg.text = PpArgText.pooled
    arg.at = length(ex.arg_text)
    for (j in range(lo, hi)) {
        if (j > lo && ex.inv[d].raw[j].tok.has_space) {
            ex.arg_text |> push(' 'u8)
        }
        put_spelling(ex, pp, ex.inv[d].raw[j], ex.arg_text)
    }
    arg.len = length(ex.arg_text) - arg.at
}

//! the replacement of `m` called by `name` (arguments in slot `d`, -1 for an object-like macro;
//! `last` its end) pushed as a context that disables `m`; the first token takes the name's place on
//! its line, and an empty replacement gives it to the next token
[arch(at="ARCHITECTURE_EXPAND.md#pp-substitute")]
def private expand_macro(var ex : PpExpander; var pp : Preprocessor; m : int; name : PpOutToken; d : int; last : PpOutToken) {
    let call = record_call(ex, pp, m, d, name, last)
    var out <- buffer(ex)
    let first = pp.macros[m].first
    substitute(ex, pp, m, d, call, first, first + pp.macros[m].count, out)
    drop_placemarkers(out)

    for (o in out) {
        o.call = call
        o.pline = ex.calls[call].pline
        o.pname = ex.calls[call].pname
    }
    if (empty(out)) {
        ex.carry_bol = ex.carry_bol || name.tok.at_bol
        ex.carry_space = ex.carry_space || name.tok.has_space
        recycle(ex, out)
        return
    }
    out[0].tok.at_bol = name.tok.at_bol
    out[0].tok.has_space = name.tok.has_space
    push_context(ex, out, m, false)
}

// Substitution

//! the placemarkers of a finished replacement dropped (C11 6.10.3.3p3)
def private drop_placemarkers(var toks : array<PpOutToken>) {
    var n = 0
    for (i in range(length(toks))) {  // nolint:PERF018 - compacts in place, writing behind the read
        if (toks[i].tok.kind != PLACEMARKER) {
            toks[n] = toks[i]
            n++
        }
    }
    toks |> resize(n)
}

//! the parameter of `m` that `h` names, -1 when none
def private param_of(pp : Preprocessor; m : int; h : PpHeld) : int {
    return -1 if (h.kind != int(PpTok.IDENTIFIER) || !pp.macros[m].function_like)
    let params & = unsafe(pp.macros[m].params)
    for (i in range(length(params))) {
        return i if (params[i] == h.sym)
    }
    return -1
}

//! a body token as a token of the replacement
def private body_token(h : PpHeld) : PpOutToken {
    return PpOutToken(tok = PpToken(kind = h.kind, file = h.file, offset = h.offset, len = h.len, line = h.line, col = h.col, sym = h.sym,
                                    has_space = h.has_space), spelled = PpSpelled.body, at = h.at, len = h.len, call = -1)
}

//! the index of the `)` closing the `(` at body index `open`, `hi` when none does
def private closing_paren(pp : Preprocessor; open, hi : int) : int {
    var nest = 0
    for (i in range(open, hi)) {
        if (pp.macro_body[i].kind == int(PpTok.LPAREN)) {
            nest++
        } elif (pp.macro_body[i].kind == int(PpTok.RPAREN)) {
            nest--
            return i if (nest == 0)
        }
    }
    return hi
}

//! whether body index `i` of `m` starts `__VA_OPT__ (`: in a function-like macro that is not variadic
//! it is clang's warning at the `#define`, and empty
def private va_opt_at(pp : Preprocessor; m, i, hi : int) : bool {
    return (pp.macros[m].function_like && pp.macro_body[i].sym == pp.sym_va_opt && i + 1 < hi
        && pp.macro_body[i + 1].kind == int(PpTok.LPAREN))
}

//! argument `p` of slot `d` macro-expanded, once, as a context of its own whose end ends the
//! input (C11 6.10.3.1), as clang does in an `#if` line too: `defined`'s operand is expanded there;
//! its range in the slot's `exp`
[arch(at="ARCHITECTURE_EXPAND.md#pp-substitute")]
def private expanded_arg(var ex : PpExpander; var pp : Preprocessor; d, p, call : int) : int2 {
    return ex.inv[d].exp_at[p] if (ex.inv[d].exp_at[p].x >= 0)
    var toks <- buffer(ex)
    toks |> reserve(ex.inv[d].raw_at[p + 1] - ex.inv[d].raw_at[p])
    for (i in range(ex.inv[d].raw_at[p], ex.inv[d].raw_at[p + 1])) {
        toks |> push(ex.inv[d].raw[i])
    }
    push_context(ex, toks, -1, true)
    let bol = ex.carry_bol
    let space = ex.carry_space
    let state = ex.defined_state
    let condition = ex.condition
    let arg_call = ex.arg_call
    let arg_k = ex.arg_k
    let va_opt = ex.va_opt
    ex.carry_bol = false
    ex.carry_space = false
    ex.defined_state = 0
    ex.condition = false
    ex.arg_call = call
    ex.arg_k = p
    ex.va_opt = 0
    ex.pre_expanding++
    let start = length(ex.inv[d].exp)
    var t : PpOutToken
    while (next_expanded(ex, pp, t)) {
        ex.inv[d].exp |> push(t)
    }
    pop_context(ex)
    ex.pre_expanding--
    ex.va_opt = va_opt
    ex.arg_call = arg_call
    ex.arg_k = arg_k
    ex.carry_bol = bol
    ex.carry_space = space
    ex.defined_state = state
    ex.condition = condition
    ex.inv[d].exp_at[p] = int2(start, length(ex.inv[d].exp))
    return ex.inv[d].exp_at[p]
}

//! `lhs ## rhs` (C11 6.10.3.3): the joined spelling, one token by the pp lexer's rules, in the
//! place of `lhs`; with clang's error at `call`'s use, the `##` at body index `op` its spelling,
//! and both tokens kept, when it is no single token
[arch(at="ARCHITECTURE_EXPAND.md#pp-paste")]
def private paste(var ex : PpExpander; var pp : Preprocessor; call, op : int; var out : array<PpOutToken>; rhs : PpOutToken) {
    let last = length(out) - 1
    let lhs = out[last]
    let at = length(ex.text)
    put_spelling(ex, pp, lhs, ex.text)
    put_spelling(ex, pp, rhs, ex.text)
    let kind = pasted_kind(ex, at)
    if (kind < 0) {
        diag_in_body(pp, PpSeverity.error, call, pp.macro_body[op], "pasting formed '{pp_printable_name(unsafe(addr(ex.text[at])), 0, length(ex.text) - at)}', an invalid preprocessing token")
        ex.text |> resize(at)
        out |> push(rhs)
        return
    }
    var t = lhs
    t.tok.kind = kind
    t.tok.sym = -1
    t.painted = false
    t.copy = 0
    t.made = true
    t.at = at
    t.len = length(ex.text) - at
    t.spelled = PpSpelled.scratch
    if (kind == int(PpTok.IDENTIFIER)) {
        t.tok.sym = pp_intern_spelling(pp.lx, ex.text, at)
        t.spelled = PpSpelled.symbol
        ex.text |> resize(at)
        if (pp_poisoned(pp, t.tok.sym)) {
            diag_in_body(pp, PpSeverity.error, call, pp.macro_body[op], "attempt to use a poisoned identifier")
        } elif (!empty(pp_va_name_warning(pp, t.tok.sym))) {
            diag_in_body(pp, PpSeverity.warning, call, pp.macro_body[op], pp_va_name_warning(pp, t.tok.sym))
        }
    }
    out[last] = t
}


//! the kind of the one pp-token the text pool spells from `at` to its end, -1 when it is none or
//! more than one: a run of letters, digits and `_` is a name or a number without a lexer; anything
//! else is lexed from the scratch lexer's own buffer
[arch(at="ARCHITECTURE_EXPAND.md#pp-paste")]
def private pasted_kind(var ex : PpExpander; at : int) : int {
    var simple = true
    for (i in range(at, length(ex.text))) {
        let c = int(ex.text[i])
        simple = simple && (is_alpha(c) || is_number(c) || c == '_')
    }
    if (simple) {
        return int(is_number(int(ex.text[at])) ? PpTok.PP_NUMBER : PpTok.IDENTIFIER)
    }
    var bytes <- ex.scratch.flex.bytes
    bytes |> clear()
    bytes |> reserve(length(ex.text) - at + 1)
    for (i in range(at, length(ex.text))) {
        bytes |> push(ex.text[i])
    }
    pp_open(ex.scratch, bytes, -1)
    return -1 if (!pp_next(ex.scratch) || ex.scratch.tok.offset != 0 || ex.scratch.tok.len != length(ex.text) - at)
    let kind = ex.scratch.tok.kind
    return -1 if (kind == int(PpTok.OTHER) || pp_next(ex.scratch))
    return kind
}

//! the tokens `src[lo .. hi)` appended to `out` as an operand: pasted onto the last token when
//! `paste_before`, a placemarker with `space` for an empty operand that `##` follows or that is in
//! `__VA_OPT__`'s contents; the first token takes `space` when it is not pasted, and a placemarker's
//! space when it is pasted onto one, as clang spaces a paste result
[arch(at="ARCHITECTURE_EXPAND.md#pp-paste")]
def private append_operand(var ex : PpExpander; var pp : Preprocessor; call, op : int; var out : array<PpOutToken>; src : array<PpOutToken>; lo, hi : int;
                           paste_before, paste_after, space : bool) {
    if (hi == lo) {
        if (!paste_before && (paste_after || ex.va_opt > 0)) {
            out |> push(PpOutToken(tok = PpToken(kind = PLACEMARKER, has_space = space)))
        }
        return
    }
    var start = lo
    var onto_placemarker = false
    var marker_space = false
    out |> reserve(length(out) + hi - lo)
    if (paste_before && !empty(out)) {
        if (out[length(out) - 1].tok.kind == PLACEMARKER) {
            onto_placemarker = true
            marker_space = out[length(out) - 1].tok.has_space
            out |> pop()
        } elif (src[lo].tok.kind == PLACEMARKER) {
            start++
        } else {
            paste(ex, pp, call, op, out, src[lo])
            start++
        }
    }
    for (i in range(start, hi)) {
        out |> push(src[i])
        if (i == lo) {
            out[length(out) - 1].tok.has_space = onto_placemarker ? marker_space : out[length(out) - 1].tok.has_space || space
        }
    }
}

//! one token appended to `out`, pasted onto the last token when `paste_before` - onto a placemarker
//! it takes the placemarker's space
[arch(at="ARCHITECTURE_EXPAND.md#pp-paste")]
def private append_token(var ex : PpExpander; var pp : Preprocessor; call, op : int; var out : array<PpOutToken>; t : PpOutToken; paste_before : bool) {
    if (paste_before && !empty(out)) {
        if (out[length(out) - 1].tok.kind != PLACEMARKER) {
            paste(ex, pp, call, op, out, t)
            return
        }
        let marker_space = out[length(out) - 1].tok.has_space
        out |> pop()
        out |> push(t)
        out[length(out) - 1].tok.has_space = marker_space
        return
    }
    out |> push(t)
}

//! whether body index `i` of `m` is a comma that `## __VA_ARGS__` with no `##` after it follows when
//! the call of slot `d` wrote no variadic argument: the GNU comma goes, and with it a `##` before it,
//! as clang drops both (`x ## , ## __VA_ARGS__` of `A(1)` is `1`)
[arch(at="ARCHITECTURE_EXPAND.md#pp-substitute")]
def private elided_comma(ex : PpExpander; pp : Preprocessor; m, d, i, hi : int) : bool {
    let after_paste = i + 3 < hi && pp.macro_body[i + 3].kind == int(PpTok.HASHHASH)
    return false if (!pp.macros[m].variadic || !ex.inv[d].elided || i + 2 >= hi || pp.macro_body[i].kind != int(PpTok.COMMA) || after_paste)
    return pp.macro_body[i + 1].kind == int(PpTok.HASHHASH) && param_of(pp, m, pp.macro_body[i + 2]) == length(pp.macros[m].params) - 1
}

//! The paste state of one replacement, clang's stream rule over its tokens (`TokenLexer`): a `##`
//! of the body is an operator when a token is before it that is no operator's right-hand side, and
//! the operator's right-hand side is the next token, a `##` included; `op` the body index of the
//! operator waiting for its right-hand side, `held` that of a `##` taken as a token and held until
//! the next element shows clang's substitution does not drop it, `held_op` the operator it is the
//! right-hand side of (-1 for none), `start` the length of `out` when the replacement began.
struct private HashRun {
    start : int
    op : int = -1
    held : int = -1
    held_op : int = -1
}

//! the held `##` appended to `out`: pasted onto the last token as its operator's right-hand side,
//! which keeps both on a failed paste, or as a token when it has no operator
[arch(at="ARCHITECTURE_EXPAND.md#pp-paste")]
def private commit_held(var ex : PpExpander; var pp : Preprocessor; call : int; var out : array<PpOutToken>; var run : HashRun) {
    return if (run.held < 0)
    let t = body_token(pp.macro_body[run.held])
    if (run.held_op >= 0) {
        paste(ex, pp, call, run.held_op, out, t)
    } else {
        out |> push(t)
    }
    run.held = -1
}

//! the `##` last in the stream dropped, as clang drops it for an empty operand after it: the held
//! one, its operator waiting again, or else the waiting operator; true when that operator went
[arch(at="ARCHITECTURE_EXPAND.md#pp-paste")]
def private drop_hashhash(var run : HashRun) : bool {
    if (run.held >= 0) {
        run.held = -1
        run.op = run.held_op
        return false
    }
    let dropped = run.op >= 0
    run.op = -1
    return dropped
}

//! the `##` at body index `i` met in the stream: the waiting operator's right-hand side, held; after
//! a placemarker's operator, which clang's substitution eats, read afresh; an operator when a token
//! is before it, else a token, held
[arch(at="ARCHITECTURE_EXPAND.md#pp-paste")]
def private hashhash_met(var ex : PpExpander; var pp : Preprocessor; call, i : int; var out : array<PpOutToken>; var run : HashRun) {
    if (run.op >= 0 && run.held < 0) {
        if (out[length(out) - 1].tok.kind != PLACEMARKER) {
            run.held = i
            run.held_op = run.op
            run.op = -1
            return
        }
        out |> pop()
        run.op = -1
    }
    commit_held(ex, pp, call, out, run)
    if (length(out) > run.start) {
        run.op = i
    } else {
        run.held = i
        run.held_op = -1
    }
}

//! `__VA_OPT__ ( ... )` at body index `i` of `m` appended to `out` as an operand, its contents
//! replaced when the variadic argument expands to a token (`va_opt_content`); empty, it eats the
//! `##` after it when a `##` before it is pending, and drops the `##` before it when none is after
//! it; the body index past what it took and the space of the token after it (`va_opt_tail_space`)
[arch(at="ARCHITECTURE_EXPAND.md#pp-substitute")]
def private append_va_opt(var ex : PpExpander; var pp : Preprocessor; m, d, call, i, hi : int; beside, space : bool;
                          var out : array<PpOutToken>; var run : HashRun) : tuple<next : int; space : bool> {
    let close = closing_paren(pp, i + 1, hi)
    var content <- va_opt_content(ex, pp, m, d, call, i + 2, close)
    let tail = va_opt_tail_space(pp, content, i + 2, close)
    let paste_after = close + 1 < hi && pp.macro_body[close + 1].kind == int(PpTok.HASHHASH)
    var next = close + 1
    if (empty(content) && paste_after && (run.op >= 0 || run.held >= 0)) {
        next++
    } elif (empty(content) && beside && !paste_after) {
        drop_hashhash(run)
    } else {
        let pastes = run.op >= 0 && run.held < 0
        let op = run.op
        commit_held(ex, pp, call, out, run)
        append_operand(ex, pp, call, op, out, content, 0, length(content), pastes, paste_after, (space || (tail && empty(content))) && !beside)
        run.op = -1
        if (paste_after && !empty(content) && out[length(out) - 1].tok.kind == PLACEMARKER) {
            out[length(out) - 1].tok.has_space = out[length(out) - 1].tok.has_space || tail
        }
    }
    let next_space = (space && only_placemarkers(content)) || tail
    recycle(ex, content)
    return (next = next, space = next_space)
}

//! empty parameter `p` of `m` beside `##` in slot `d`, as clang's substitution reads it by kind: with
//! a `##` after it while a `##` before it is pending, it eats the one after (1); with none after, it
//! drops the `##` last in the stream (`drop_hashhash`), and the GNU comma before it when it was the
//! waiting operator's left-hand side and the call wrote no variadic argument (0); else -1, a placemarker
[arch(at="ARCHITECTURE_EXPAND.md#pp-paste")]
def private empty_operand(ex : PpExpander; pp : Preprocessor; m, d, p : int; beside, paste_after : bool; var out : array<PpOutToken>; var run : HashRun) : int {
    return 1 if (paste_after && (run.op >= 0 || run.held >= 0))
    return -1 if (!beside || paste_after)
    let last_param = pp.macros[m].variadic && p == length(pp.macros[m].params) - 1
    if (drop_hashhash(run) && last_param && ex.inv[d].elided && !empty(out) && out[length(out) - 1].tok.kind == int(PpTok.COMMA)) {
        out |> pop()
    }
    return 0
}

//! `#` at body index `i` of `m` before a parameter or `__VA_OPT__ ( ... )` appended to `out`: the
//! string literal of the argument or content as written (`stringified`), with the space of the `#`
//! or the pending one, the right-hand side of a waiting operator; the body index past it, -1 with
//! nothing appended when no operand follows
[arch(at="ARCHITECTURE_EXPAND.md#pp-substitute")]
def private append_stringified(var ex : PpExpander; var pp : Preprocessor; m, d, call, i, hi : int; space : bool;
                               var out : array<PpOutToken>; var run : HashRun) : int {
    let b = pp.macro_body[i]
    var s : PpOutToken
    var next = i + 2
    let p = param_of(pp, m, pp.macro_body[i + 1])
    if (p >= 0) {
        s = stringified(ex, pp, ex.inv[d].raw, ex.inv[d].raw_at[p], ex.inv[d].raw_at[p + 1], body_token(b))
    } elif (va_opt_at(pp, m, i + 1, hi)) {
        let close = closing_paren(pp, i + 2, hi)
        var content <- va_opt_content(ex, pp, m, d, call, i + 3, close)
        s = stringified(ex, pp, content, 0, length(content), body_token(b))
        recycle(ex, content)
        next = close + 1
    } else {
        return -1
    }
    s.tok.has_space = b.has_space || space
    let pastes = run.op >= 0 && run.held < 0
    let op = run.op
    commit_held(ex, pp, call, out, run)
    append_token(ex, pp, call, op, out, s, pastes)
    run.op = -1
    return next
}

//! the replacement of body indices `lo .. hi` of `m` into `out` (C11 6.10.3.1-3): `#` stringifies
//! an argument as written, a parameter beside `##` is its argument as written, any other parameter
//! its argument expanded, and `__VA_OPT__ ( ... )` its content when the variadic argument expands to
//! a token; a token pastes when it is an operator's right-hand side by the stream rule (`HashRun`),
//! and an empty operand takes a `##` by kind (`empty_operand`); an operator left waiting at the end
//! (`N(a,b) a ## ## b` of `N(1,)`) is dropped with no diagnostic, as C17 6.10.3.3p3 leaves it
//! undefined and clang reads past the replacement there; clang's leading-space rule throughout
[arch(at="ARCHITECTURE_EXPAND.md#pp-substitute")]
def private substitute(var ex : PpExpander; var pp : Preprocessor; m, d, call, lo, hi : int; var out : array<PpOutToken>) {
    var space = false
    var run = HashRun(start = length(out))
    var i = lo
    while (i < hi) {
        let b = pp.macro_body[i]
        let beside = i > lo && pp.macro_body[i - 1].kind == int(PpTok.HASHHASH)
        let pastes = run.op >= 0 && run.held < 0
        let op = run.op
        if (beside && elided_comma(ex, pp, m, d, i, hi)) {
            drop_hashhash(run)
            i += 3
            continue
        }
        if (b.kind == int(PpTok.HASHHASH)) {
            hashhash_met(ex, pp, call, i, out, run)
            i++
            continue
        }
        if ((i > lo || ex.va_opt > 0) && !beside && b.has_space) {
            space = true
        }
        if (b.kind == int(PpTok.HASH) && pp.macros[m].function_like && i + 1 < hi) {
            let next = append_stringified(ex, pp, m, d, call, i, hi, space, out, run)
            if (next >= 0) {
                space = false
                i = next
                continue
            }
        }
        if (va_opt_at(pp, m, i, hi)) {
            let done = append_va_opt(ex, pp, m, d, call, i, hi, beside, space, out, run)
            i = done.next
            space = done.space
            continue
        }
        let p = param_of(pp, m, b)
        if (p < 0) {
            var t = body_token(b)
            t.tok.has_space = t.tok.has_space || space
            space = false
            if (run.held >= 0) {
                commit_held(ex, pp, call, out, run)
            }
            append_token(ex, pp, call, op, out, t, pastes)
            run.op = -1
            i++
            continue
        }
        let paste_after = i + 1 < hi && pp.macro_body[i + 1].kind == int(PpTok.HASHHASH)
        i++
        let lo_raw = ex.inv[d].raw_at[p]
        let hi_raw = ex.inv[d].raw_at[p + 1]
        let taken = hi_raw == lo_raw ? empty_operand(ex, pp, m, d, p, beside, paste_after, out, run) : -1
        if (taken >= 0) {
            i += taken
            continue
        }
        if (run.held >= 0) {
            commit_held(ex, pp, call, out, run)
        }
        let gnu_comma = pastes && pp.macros[m].variadic && p == length(pp.macros[m].params) - 1 && out[length(out) - 1].tok.kind == int(PpTok.COMMA)
        let copied = length(out)
        if (gnu_comma) {
            append_operand(ex, pp, call, op, out, ex.inv[d].raw, lo_raw, hi_raw, false, paste_after, false)
        } elif (beside || paste_after) {
            append_operand(ex, pp, call, op, out, ex.inv[d].raw, lo_raw, hi_raw, pastes, paste_after, space && !beside)
        } else {
            let r = expanded_arg(ex, pp, d, p, call)
            append_operand(ex, pp, call, op, out, ex.inv[d].exp, r.x, r.y, false, false, space)
            if (r.y > r.x) {
                out[length(out) - (r.y - r.x)].tok.has_space = space
            }
        }
        run.op = -1
        mark_copies(ex, out, copied, call, p)
        space = space && hi_raw == lo_raw
    }
    commit_held(ex, pp, call, out, run)
}

//! the tokens of `out` from `from` on, an argument's tokens substituted for parameter `k` of
//! `call`, marked as copies of it: each run of tokens that were in one copy before and handed out
//! under one call gets one entry of `copies` whose `outer` is that copy and `from_call` that call;
//! a placemarker is no copy
[arch(at="ARCHITECTURE_EXPAND.md#pp-copies")]
def private mark_copies(var ex : PpExpander; var out : array<PpOutToken>; from, call, k : int) {
    var before = -1
    var before_call = -2
    var entry = 0
    for (i in range(from, length(out))) {
        continue if (out[i].tok.kind == PLACEMARKER)
        if (out[i].copy != before || out[i].call != before_call) {
            before = out[i].copy
            before_call = out[i].call
            entry = length(ex.copies)
            ex.copies |> push(PpArgCopy(call = call, k = k, outer = before, from_call = before_call))
        }
        out[i].copy = entry
    }
}

//! the content of `__VA_OPT__ ( ... )`, body indices `lo .. hi` of `m`, replaced when the
//! variadic argument of slot `d` expands to at least one token, else empty; an empty argument in it
//! is a placemarker, and its placemarkers stay, so a `##` beside `__VA_OPT__` pastes with them
//! (C23 6.10.5.1, clang's reading)
[arch(at="ARCHITECTURE_EXPAND.md#pp-substitute")]
def private va_opt_content(var ex : PpExpander; var pp : Preprocessor; m, d, call, lo, hi : int) : array<PpOutToken> {
    var content <- buffer(ex)
    return <- content if (!pp.macros[m].variadic)
    let r = expanded_arg(ex, pp, d, length(pp.macros[m].params) - 1, call)
    if (r.y > r.x) {
        ex.va_opt++
        substitute(ex, pp, m, d, call, lo, hi, content)
        ex.va_opt--
    }
    return <- content
}

//! the space clang gives the token after `__VA_OPT__ ( ... )`, its contents at body indices
//! `lo .. close)` replaced by `content`: the `)`'s, or a placemarker's ending the contents; when they
//! are dropped, any space inside the parentheses
[arch(at="ARCHITECTURE_EXPAND.md#pp-substitute")]
def private va_opt_tail_space(pp : Preprocessor; content : array<PpOutToken>; lo, close : int) : bool {
    if (empty(content)) {
        for (k in range(lo, close + 1)) {
            return true if (pp.macro_body[k].has_space)
        }
        return false
    }
    let last = content[length(content) - 1]
    return pp.macro_body[close].has_space || (last.tok.kind == PLACEMARKER && last.tok.has_space)
}

//! whether `toks` holds no token but placemarkers
def private only_placemarkers(toks : array<PpOutToken>) : bool {
    for (t in toks) {
        return false if (t.tok.kind != PLACEMARKER)
    }
    return true
}

//! `# arg` (C11 6.10.3.2): the tokens `src[lo .. hi)` spelled in a string literal, one blank where
//! a token has space before it, `\` and `"` escaped in string and character literals, a final
//! unescaped `\` dropped with clang's warning; at `at`
[arch(at="ARCHITECTURE_EXPAND.md#pp-stringify")]
def private stringified(var ex : PpExpander; var pp : Preprocessor; src : array<PpOutToken>; lo, hi : int; at : PpOutToken) : PpOutToken {
    var t = at
    t.tok.kind = int(PpTok.STRING_LITERAL)
    t.tok.sym = -1
    t.painted = false
    t.made = true
    t.spelled = PpSpelled.scratch
    t.at = length(ex.text)
    ex.text |> push('"'u8)
    var first = true
    for (i in range(lo, hi)) {
        let k = src[i].tok.kind
        continue if (k == PLACEMARKER)
        if (!first && src[i].tok.has_space) {
            ex.text |> push(' 'u8)
        }
        first = false
        let from = length(ex.text)
        put_spelling(ex, pp, src[i], ex.text)
        if (k == int(PpTok.STRING_LITERAL) || k == int(PpTok.CHAR_CONSTANT)) {
            escape_from(ex, from)
        }
    }
    var backslashes = 0
    while (length(ex.text) - backslashes - 1 > t.at && ex.text[length(ex.text) - backslashes - 1] == '\\'u8) {
        backslashes++
    }
    if (backslashes % 2 == 1) {
        ex.text |> pop()
        diag(pp, PpSeverity.warning, src[hi - 1], "invalid string literal, ignoring final '\\'")
    }
    ex.text |> push('"'u8)
    t.len = length(ex.text) - t.at
    return t
}

//! the bytes of the text pool from `from` on as clang's `Lexer::Stringify` writes a literal: `\` and
//! `"` escaped, a newline - `\n`, `\r`, `\r\n` or `\n\r`, which a raw string holds - the escape `\n`
[arch(at="ARCHITECTURE_EXPAND.md#pp-stringify")]
def private escape_from(var ex : PpExpander; from : int) {
    var changes = false
    for (i in range(from, length(ex.text))) {
        let c = ex.text[i]
        changes ||= c == '\\'u8 || c == '"'u8 || c == '\n'u8 || c == '\r'u8
    }
    return if (!changes)
    let src <- [for (i in range(from, length(ex.text))); ex.text[i]]
    ex.text |> resize(from)
    var i = 0
    let n = length(src)
    while (i < n) {
        let c = src[i]
        if (c == '\n'u8 || c == '\r'u8) {
            ex.text |> push('\\'u8) // nolint:STYLE012 - appends to the pool's earlier tokens
            ex.text |> push('n'u8)
            i += i + 1 < n && (src[i + 1] == '\n'u8 || src[i + 1] == '\r'u8) && src[i + 1] != c ? 2 : 1
        } else {
            if (c == '\\'u8 || c == '"'u8) {
                ex.text |> push('\\'u8)
            }
            ex.text |> push(c)
            i++
        }
    }
}

// Builtins

let private MONTHS <- ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

let private WEEKDAYS <- ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

//! the UTC calendar of `epoch` seconds: year, month (1-12), day, hours, minutes, seconds, weekday
//! (0 Sunday), by days-from-civil's inverse
def private civil(epoch : int64) : tuple<y : int; mo : int; d : int; h : int; mi : int; s : int; wd : int> {
    let days = int(epoch >= 0l ? epoch / 86400l : (epoch - 86399l) / 86400l)
    let secs = int(epoch - int64(days) * 86400l)
    let z = days + 719468
    let era = (z >= 0 ? z : z - 146096) / 146097
    let doe = z - era * 146097
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    let mp = (5 * doy + 2) / 153
    let day = doy - (153 * mp + 2) / 5 + 1
    let month = mp < 10 ? mp + 3 : mp - 9
    let year = yoe + era * 400 + (month <= 2 ? 1 : 0)
    let wd = (days % 7 + 11) % 7
    return (y = year, mo = month, d = day, h = secs / 3600, mi = secs / 60 % 60, s = secs % 60, wd = wd)
}

//! the decimal digits of `n` appended to the text pool
def private put_number(var ex : PpExpander; n : int64) {
    let at = length(ex.text)
    var v = n
    while (true) {
        ex.text |> push(uint8('0' + int(v % 10l)))
        v /= 10l
        break if (v == 0l)
    }
    var lo = at
    var hi = length(ex.text) - 1
    while (lo < hi) {
        let c = ex.text[lo]
        ex.text[lo] = ex.text[hi]
        ex.text[hi] = c
        lo++
        hi--
    }
}

//! `n`, 0 to 99, as two characters appended to the text pool, `pad` before a single digit
def private put_two(var ex : PpExpander; n : int; pad : uint8) {
    ex.text |> push(n < 10 ? pad : uint8('0' + n / 10))  // nolint:STYLE012 - appends to the pool
    ex.text |> push(uint8('0' + n % 10))
}

//! the bytes of `s` past its last `/` when `last_component`, appended to the text pool, escaped when
//! `escaped` as clang's `Lexer::Stringify` escapes a file name: `\` and `"` behind a `\`, and a
//! newline or a carriage return - a `\r\n` or `\n\r` pair as one - as `\n`
[arch(at="ARCHITECTURE_EXPAND.md#pp-builtins")]
def private put_text(var ex : PpExpander; s : string; escaped, last_component : bool) {
    peek_data(s) $(chars) {
        var from = 0
        if (last_component) {
            for (c, i in chars, count()) {
                if (c == '/'u8) {
                    from = i + 1
                }
            }
        }
        var i = from
        while (i < length(chars)) {
            let c = chars[i]
            i++
            if (escaped && (c == '\n'u8 || c == '\r'u8)) {
                if (i < length(chars) && (chars[i] == '\n'u8 || chars[i] == '\r'u8) && chars[i] != c) {
                    i++
                }
                ex.text |> push('\\'u8)  // nolint:STYLE012 - appends to the pool
                ex.text |> push('n'u8)
                continue
            }
            if (escaped && (c == '\\'u8 || c == '"'u8)) {
                ex.text |> push('\\'u8)
            }
            ex.text |> push(c)
        }
    }
}

//! presumed name `name` (an index of `pp.names`) as `__FILE__` spells it: a file's own path with the
//! first entry of `pp.file_macro_map` that names it replaced, a folder's (`/`-ended) as a prefix, a
//! file's as the whole name, its `.` components kept, as the native build from the root names it; a
//! name a `#line` or line marker writes as written
def private macro_path(pp : Preprocessor; name : int) : string {
    let path = pp.names[name]
    return path if ((pp.name_of?[path] ?? -1) != name)
    for (prefix in pp.file_macro_map) {
        if (ends_with(prefix.from, "/") ? starts_with(path, prefix.from) : path == prefix.from) {
            return prefix.to + slice(path, length(prefix.from))
        }
    }
    return path
}

// the presumed name `__BASE_FILE__` takes, as clang walks the include stack from the current place
// to its outermost: the name in force before the main file's first open flag-1 line marker, else the
// main file's own presumed name where it is (its `#line` name at the `#include` the current file is under)
def private base_name_id(pp : Preprocessor) : int {
    let main = empty(pp.frames) ? pp.state : pp.frames[0].state
    return main.markers > 0 ? pp.marker_names[0] : main.pname
}

//! the token a builtin name `t` stands for (C11 6.10.8, clang's extensions): its place, its value
//! spelled in the text pool, no string made
[arch(at="ARCHITECTURE_EXPAND.md#pp-builtins")]
def private builtin_token(var ex : PpExpander; pp : Preprocessor; b : PpBuiltin; t : PpOutToken) : PpOutToken {
    let from_source = t.call < 0
    let pname = from_source ? t.pname : ex.calls[t.call].pname
    let at = length(ex.text)
    if (b == PpBuiltin.line) {
        put_number(ex, int64(from_source ? t.pline : ex.calls[t.call].end_pline))
        return pooled_token(ex, int(PpTok.PP_NUMBER), at, t)
    } elif (b == PpBuiltin.counter) {
        put_number(ex, int64(ex.counter))
        ex.counter++
        return pooled_token(ex, int(PpTok.PP_NUMBER), at, t)
    } elif (b == PpBuiltin.include_level) {
        put_number(ex, long_length(pp.frames))
        return pooled_token(ex, int(PpTok.PP_NUMBER), at, t)
    } elif (b == PpBuiltin.flt_eval_method) {
        put_number(ex, 0l)
        return pooled_token(ex, int(PpTok.PP_NUMBER), at, t)
    }
    ex.text |> push('"'u8)
    if (b == PpBuiltin.file_name) {
        put_text(ex, pp.names[pname], true, true)
    } elif (b == PpBuiltin.file) {
        put_text(ex, macro_path(pp, pname), true, false)
    } elif (b == PpBuiltin.base_file) {
        put_text(ex, macro_path(pp, base_name_id(pp)), true, false)
    } else {
        let c = civil(ex.epoch)
        if (b == PpBuiltin.timestamp) {
            put_text(ex, WEEKDAYS[c.wd], false, false)
            ex.text |> push(' 'u8)
        }
        if (b != PpBuiltin.time) {
            put_text(ex, MONTHS[c.mo - 1], false, false)
            ex.text |> push(' 'u8)
            put_two(ex, c.d, ' 'u8)
            ex.text |> push(' 'u8)
        }
        if (b == PpBuiltin.date) {
            put_number(ex, int64(c.y))
        } else {
            put_two(ex, c.h, '0'u8)
            ex.text |> push(':'u8)
            put_two(ex, c.mi, '0'u8)
            ex.text |> push(':'u8)
            put_two(ex, c.s, '0'u8)
        }
        if (b == PpBuiltin.timestamp) {
            ex.text |> push(' 'u8)
            put_number(ex, int64(c.y))
        }
    }
    ex.text |> push('"'u8)
    return pooled_token(ex, int(PpTok.STRING_LITERAL), at, t)
}

//! a `#define` (`undef` false) or an `#undef` of `name`: of a builtin name no macro defines, clang's
//! warning; an `#undef` removes the builtin for the rest of the unit, as clang does
[arch(at="ARCHITECTURE_EXPAND.md#pp-builtins")]
def private builtin_changed(var ex : PpExpander; var pp : Preprocessor; name : PpToken; undef : bool) {
    return if (!key_exists(ex.builtin_of, name.sym))
    if (!pp_defined(pp, name.sym)) {
        diag(pp, PpSeverity.warning, PpOutToken(tok = name, pname = pp.state.pname, pline = uint(name.line) + pp.state.line_delta, call = -1),
             undef ? "undefining builtin macro" : "redefining builtin macro")
    }
    if (undef) {
        ex.builtin_of |> erase(name.sym)
    }
}

//! the text of the `_Pragma` string literal `str` (C11 6.10.9) as the scratch lexer's input: the
//! prefix and the quotes off, `\"` and `\\` read as one character each
def private open_destringized(var ex : PpExpander; var pp : Preprocessor; str : PpOutToken) {
    let span = pp_span_of(pp, str)
    var bytes <- ex.scratch.flex.bytes
    bytes |> clear()
    var open = 0
    while (unsafe(span.data[open]) != '"'u8) {
        open++
    }
    var i = open + 1
    while (i < span.len - 1) {
        let c = unsafe(span.data[i])
        if (c == '\\'u8 && i + 1 < span.len - 1 && (unsafe(span.data[i + 1]) == '\\'u8 || unsafe(span.data[i + 1]) == '"'u8)) {
            i++
        }
        bytes |> push(unsafe(span.data[i]))
        i++
    }
    pp_open(ex.scratch, bytes, str.tok.file)
}

//! a query of the `#if` evaluator read in the text after its name `t`, as clang reads one there:
//! `__has_include`, `__has_include_next` and `__has_embed` are clang's error and handed out as
//! they are; any other is replaced by its answer (`pp_eval_query`), its operand read with expansion
//! but for the queries clang reads unexpanded, `__has_c_attribute`'s answer but 0 with clang's `L`.
//! The token after the name is read unexpanded, as clang reads it: one in place of the `(` is
//! clang's error and consumed, the answer 0. A query the input - an argument's, the unit's - ends
//! in before its `(`, or before its `)`, is clang's error where the reader stands - the second after
//! the operand's own errors, as clang evaluates what it read - and nothing is handed out (false)
[arch(at="ARCHITECTURE_EXPAND.md#pp-builtins")]
def private text_query(var ex : PpExpander; var pp : Preprocessor; var t : PpOutToken) : bool {
    let name = t
    let sym = name.tok.sym
    if (sym == pp.sym_has_include || sym == pp.sym_has_include_next || sym == pp.sym_has_embed) {
        diag(pp, PpSeverity.error, name, "'{pp_name(pp, sym)}' must be used within a preprocessing directive")
        return true
    }
    var toks <- buffer(ex)
    toks |> push(name)
    var next : PpOutToken
    var read = read_raw(ex, pp, next) != -2
    if (!read) {
        diag_at_reader(pp, PpSeverity.error, "missing '(' after '{pp_name(pp, sym)}'")
        recycle(ex, toks)
        return false
    }
    if (next.tok.kind == int(PpTok.LPAREN)) {
        let raw = key_exists(pp.unexpanded_query, sym)
        var depth = 0
        while (read) {
            toks |> push(next)
            break if (next.tok.kind == int(PpTok.RPAREN) && depth == 1)
            depth += next.tok.kind == int(PpTok.LPAREN) ? 1 : next.tok.kind == int(PpTok.RPAREN) ? -1 : 0
            read = raw ? read_raw(ex, pp, next) != -2 : next_expanded(ex, pp, next)
        }
    } else {
        diag(pp, PpSeverity.error, next, "missing '(' after '{pp_name(pp, sym)}'")
    }
    pp.eval.toks |> clear()
    pp.eval.text |> clear()
    pp.eval.toks |> reserve(length(toks))
    for (k in toks) {
        let at = length(pp.eval.text)
        put_spelling(ex, pp, k, pp.eval.text)
        pp.eval.toks |> push(PpEvalToken(kind = k.tok.kind, sym = k.tok.sym, at = at, len = length(pp.eval.text) - at))
    }
    var value = 0l
    if (length(toks) > 1) {
        value = pp_eval_query(pp.eval)
        for (d in pp.eval.diags) {
            continue if (!read && d.what == "unterminated function-like macro invocation")
            if (d.token < 0 && !read) {
                diag_at_reader(pp, d.error ? PpSeverity.error : PpSeverity.warning, d.what)
            } else {
                diag(pp, d.error ? PpSeverity.error : PpSeverity.warning, toks[max(d.token, 0)], d.what)
            }
        }
    }
    if (!read) {
        diag_at_reader(pp, PpSeverity.error, "unterminated function-like macro invocation")
        recycle(ex, toks)
        return false
    }
    recycle(ex, toks)
    let at = length(ex.text)
    put_number(ex, value)
    if (value != 0l && pp_name(pp, sym) == "__has_c_attribute") {
        ex.text |> push('L'u8)
    }
    t = pooled_token(ex, int(PpTok.PP_NUMBER), at, name)
    return true
}

//! `_Pragma ( string-literal )` read after the name `t` (C11 6.10.9), its operand read with
//! expansion as clang reads it. In an argument being macro-expanded the operand is given back and
//! `_Pragma` handed out, to be done at the rescan (6.10.3.4p3); else the destringized text is lexed
//! and done as a `#pragma` line - placed at the outermost call's name when the `_Pragma` is a
//! replacement's - and the next token starts a line, as after the directive.
//! Malformed, it is clang's error, and the token read where another was expected is handed out in
//! `t`, as clang recovers
[arch(at="ARCHITECTURE_EXPAND.md#pp-builtins")]
def private do_pragma_operator(var ex : PpExpander; var pp : Preprocessor; var t : PpOutToken) : PragmaRead {
    let name = t
    let malformed = "_Pragma takes a parenthesized string literal"
    var lp, str, rp : PpOutToken
    if (!next_expanded(ex, pp, lp)) {
        diag(pp, PpSeverity.error, name, malformed)
        return PragmaRead.end
    }
    if (lp.tok.kind != int(PpTok.LPAREN)) {
        diag(pp, PpSeverity.error, name, malformed)
        t = lp
        return PragmaRead.token
    }
    if (!next_expanded(ex, pp, str)) {
        diag(pp, PpSeverity.error, name, malformed)
        return PragmaRead.end
    }
    if (str.tok.kind != int(PpTok.STRING_LITERAL)) {
        diag(pp, PpSeverity.error, name, malformed)
        t = str
        var more = t.tok.kind == int(PpTok.RPAREN) || next_expanded(ex, pp, t)
        while (more && t.tok.kind != int(PpTok.RPAREN) && !t.tok.at_bol) {
            more = next_expanded(ex, pp, t)
        }
        if (more && t.tok.kind == int(PpTok.RPAREN)) {
            more = next_expanded(ex, pp, t)
        }
        return more ? PragmaRead.token : PragmaRead.end
    }
    if (!next_expanded(ex, pp, rp)) {
        diag(pp, PpSeverity.error, name, malformed)
        return PragmaRead.end
    }
    if (rp.tok.kind != int(PpTok.RPAREN)) {
        diag(pp, PpSeverity.error, name, malformed)
        t = rp
        return PragmaRead.token
    }
    if (ex.pre_expanding > 0) {
        var operand <- buffer(ex)
        operand |> push(lp)
        operand |> push(str)
        operand |> push(rp)
        push_context(ex, operand, -1, false)
        return PragmaRead.token
    }
    let place = name.spelled == PpSpelled.body && name.call >= 0 ? ex.calls[ex.calls[name.call].outer].name : name.tok
    pp.line |> clear()
    pp.line_text |> clear()
    open_destringized(ex, pp, str)
    while (pp_next(ex.scratch)) {
        let at = length(pp.line_text)
        let span = pp_token_range(ex.scratch)
        pp.line_text |> reserve(at + span.len)
        for (i in range(span.start, span.start + span.len)) {
            pp.line_text |> push(ex.scratch.flex.bytes[i])
        }
        let st & = unsafe(ex.scratch.tok)
        let sym = st.kind == int(PpTok.IDENTIFIER) ? pp_intern_spelling(pp.lx, pp.line_text, at) : -1
        pp.line |> push(PpHeld(kind = st.kind, sym = sym, file = place.file, offset = place.offset, line = place.line, col = place.col,
                               at = at, len = span.len, has_space = st.has_space))
    }
    return run_operator_pragma(ex, pp, name, place, t)
}

//! the pragma `_Pragma` `name` placed at `place` holds, in `pp.line`, done: while a pragma's operands
//! are pulled a well-formed pack or STDC one is an annotation token handed back in `t` instead
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-operands")]
def private run_operator_pragma(var ex : PpExpander; var pp : Preprocessor; name : PpOutToken; place : PpToken; var t : PpOutToken) : PragmaRead {
    let annotating = ex.annotating
    let parser_side = annotating > 0 && parser_pragma(pp)
    let kept = (packs = length(pp.packs), pragmas = length(pp.pragmas), now = pp.pack_now)
    var stack : array<PpPackSlot>
    if (parser_side) {
        stack := pp.pack_stack
    }
    let pulling = (on = pp.pulling, ended = ex.pull_ended, last_macro = ex.pull_last_macro, macro_pragma = ex.macro_pragma)
    ex.annotating = 0
    ex.macro_pragma = name.call >= 0
    pp.pulling = false
    pp.pragma_operator = true
    pp_pragma_line(pp, place)
    pp.pragma_operator = false
    pp.pulling = pulling.on
    ex.pull_ended = pulling.ended
    ex.pull_last_macro = pulling.last_macro
    ex.macro_pragma = pulling.macro_pragma
    ex.annotating = annotating
    if (parser_side && parser_pragma_well_formed(pp, kept.packs, kept.pragmas)) {
        pp.packs |> resize(kept.packs)
        pp.pragmas |> resize(kept.pragmas)
        pp.pack_now = kept.now
        pp.pack_stack <- stack
        t = name
        t.tok.kind = int(PpTok.OTHER)
        t.made = true
        return PragmaRead.token
    }
    ex.carry_bol = true
    return PragmaRead.done
}

//! whether the parser's pragma just done, whose entries start at `packs` and `pragmas`, is
//! well-formed: a pack that is not `ignored`, a floating-point one clang's parser takes (`scoped_col`)
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-operands")]
def private parser_pragma_well_formed(pp : Preprocessor; packs, pragmas : int) : bool {
    return pp.packs[length(pp.packs) - 1].action != PpPackAction.ignored if (length(pp.packs) > packs)
    return length(pp.pragmas) > pragmas && pp.pragmas[length(pp.pragmas) - 1].scoped_col != 0
}

//! whether the pragma of `pp.line` is one clang's parser does, not its preprocessor: `pack`, the
//! four `STDC` pragmas, `clang fp` and `float_control`, which a pragma's operands read in clang's compile meet, well-formed, as one
//! annotation token, done no further
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-operands")]
def private parser_pragma(var pp : Preprocessor) : bool {
    return false if (empty(pp.line) || pp.line[0].kind != int(PpTok.IDENTIFIER))
    let word = pp_name(pp, pp.line[0].sym)
    let clang_fp = word == "clang" && length(pp.line) >= 2 && pp.line[1].kind == int(PpTok.IDENTIFIER) && pp_name(pp, pp.line[1].sym) == "fp"
    return true if (word == "pack" || word == "float_control" || clang_fp)
    return false if (word != "STDC" || length(pp.line) < 2 || pp.line[1].kind != int(PpTok.IDENTIFIER))
    let what = pp_name(pp, pp.line[1].sym)
    return what == "FP_CONTRACT" || what == "FENV_ACCESS" || what == "CX_LIMITED_RANGE" || what == "FENV_ROUND"
}

//! the tokens of `pp.line` from `from` on made a barrier context the operands are pulled from, one
//! at a time (`pull_operand`), `pp.line` keeping those before
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-operands")]
def private open_operands(var ex : PpExpander; var pp : Preprocessor; from : int) {
    var toks <- buffer(ex)
    toks |> reserve(length(pp.line) - from)
    ex.text |> reserve(length(ex.text) + length(pp.line_text))
    for (k in range(from, length(pp.line))) {
        let h = pp.line[k]
        var t = PpOutToken(tok = PpToken(kind = h.kind, file = h.file, offset = h.offset, len = h.len, line = h.line, col = h.col, sym = h.sym,
                                         has_space = h.has_space), pline = uint(h.line) + pp.state.line_delta, pname = pp.state.pname, call = -1)
        t.len = h.len
        if (h.kind == int(PpTok.IDENTIFIER)) {
            t.spelled = PpSpelled.symbol
        } else {
            t.spelled = PpSpelled.scratch
            t.at = length(ex.text)
            for (i in range(h.at, h.at + h.len)) {
                ex.text |> push(pp.line_text[i])
            }
            t.len = h.len
        }
        toks |> push(t)
    }
    pp.line |> resize(from)
    ex.pull_bases |> push(length(ex.ctx))
    push_context(ex, toks, -1, true)
    ex.in_line++
    ex.annotating++
    ex.pull_ended = false
    ex.pull_last_macro = false
}

//! the next operand macro-expanded onto `pp.line`, an inner pack or STDC `_Pragma` one annotation
//! token, any other inner pragma done on the way with its entries `unprinted`; with `raw` the next
//! token unexpanded (`read_raw`); false at the line's end
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-operands")]
def private pull_operand(var ex : PpExpander; var pp : Preprocessor; raw : bool) : bool {
    return false if (ex.pull_ended)
    var line <- pp.line
    var line_text <- pp.line_text
    let outer = pp.in_unprinted_operands
    pp.in_unprinted_operands = true
    var t : PpOutToken
    let more = raw ? read_raw(ex, pp, t) != -2 : next_expanded(ex, pp, t)
    pp.in_unprinted_operands = outer
    pp.line <- line
    pp.line_text <- line_text
    if (!more) {
        ex.pull_ended = true
        return false
    }
    ex.pull_last_macro = (t.call >= 0 && !expanded_in_place(ex, pp, t)) || t.made
    let at = length(pp.line_text)
    put_spelling(ex, pp, t, pp.line_text)
    let place = pp_diag_place(pp, t)
    pp.line |> push(PpHeld(kind = t.tok.kind, sym = t.tok.sym, file = place.file, offset = place.offset, line = place.line, col = place.col,
                           at = at, len = length(pp.line_text) - at, has_space = t.tok.has_space, spelling = place.spelling))
    return true
}

//! whether `t` is the one token of a macro called from the source that clang expands in place, no
//! expansion of its own under way after it: its body that token alone, written there (no argument
//! copy), and no name of another macro (clang's `isTrivialSingleTokenExpansion`)
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-operands")]
def private expanded_in_place(ex : PpExpander; pp : Preprocessor; t : PpOutToken) : bool {
    let call & = unsafe(pp.expansion.calls[t.call])
    return false if (call.parent >= 0 || t.copy != 0)
    let m & = unsafe(pp.macros[call.macro])
    return false if (m.count != 1)
    let sym = pp.macro_body[m.first].sym
    return sym == m.name || (!pp_defined(pp, sym) && !key_exists(ex.builtin_of, sym))
}

//! the operands' reading ended as clang's handler ends it: when the last one read came from a macro,
//! the rest of the line, macro-expanded, and its end (`eod`, an OTHER token no C token is) go on to
//! the token stream, as clang's parser meets them; else, and for a pragma an outer one's operands
//! ran or a `_Pragma` a macro's expansion made, the rest is dropped unread
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-operands")]
def private close_operands(var ex : PpExpander; var pp : Preprocessor; eod : PpHeld) {
    ex.annotating--
    let base = ex.pull_bases[length(ex.pull_bases) - 1]
    ex.pull_bases |> pop()
    var rest <- buffer(ex)
    if (empty(ex.pull_bases) && !ex.macro_pragma && !ex.pull_ended && ex.pull_last_macro) {
        var line <- pp.line
        var line_text <- pp.line_text
        var t : PpOutToken
        while (next_expanded(ex, pp, t)) {
            rest |> push(t)
        }
        pp.line <- line
        pp.line_text <- line_text
        var end = PpOutToken(tok = PpToken(kind = int(PpTok.OTHER), file = eod.file, offset = eod.offset, line = eod.line, col = eod.col),
                             pline = uint(eod.line) + pp.state.line_delta, pname = pp.state.pname, call = -1, spelled = PpSpelled.scratch,
                             at = length(ex.text), made = true)
        ex.text |> push(' 'u8)
        rest |> push(end)
    }
    while (length(ex.ctx) > base) {
        pop_context(ex)
    }
    ex.in_line--
    if (empty(rest)) {
        recycle(ex, rest)
    } else {
        push_context(ex, rest, -1, false)
    }
}

// Directive lines

//! `pp.line` macro-expanded in place: its tokens a barrier context, read with expansion, written
//! back with their spellings; in a `condition`, `defined`'s operands stay as written
[arch(at="ARCHITECTURE_EXPAND.md#pp-expand-line")]
def private expand_held_line(var ex : PpExpander; var pp : Preprocessor; condition : bool) {
    var toks <- buffer(ex)
    toks |> reserve(length(pp.line))
    for (h in pp.line) {
        var t = PpOutToken(tok = PpToken(kind = h.kind, file = h.file, offset = h.offset, len = h.len, line = h.line, col = h.col, sym = h.sym,
                                         has_space = h.has_space), pline = uint(h.line) + pp.state.line_delta, pname = pp.state.pname, call = -1)
        if (h.kind == int(PpTok.IDENTIFIER)) {
            t.spelled = PpSpelled.symbol
        } else {
            t.spelled = PpSpelled.scratch
            t.at = length(ex.text)
            ex.text |> reserve(length(ex.text) + h.len)
            for (i in range(h.at, h.at + h.len)) {
                ex.text |> push(pp.line_text[i])
            }
            t.len = h.len
        }
        toks |> push(t)
    }
    push_context(ex, toks, -1, true)
    let was_condition = ex.condition
    ex.condition = condition
    ex.defined_state = 0
    ex.in_line++
    var out <- buffer(ex)
    var t : PpOutToken
    while (next_expanded(ex, pp, t)) {
        out |> push(t)
    }
    pop_context(ex)
    ex.in_line--
    ex.condition = was_condition
    ex.defined_state = 0
    pp.line |> clear()
    pp.line_text |> clear()
    pp.line |> reserve(length(out))
    for (o in out) {
        let expanded_defined = (condition && o.tok.sym == pp.sym_defined && o.call >= 0
                && (o.copy != 0 || !pp.macros[pp.expansion.calls[o.call].macro].function_like))
        let at = length(pp.line_text)
        put_spelling(ex, pp, o, pp.line_text)
        let place = pp_diag_place(pp, o)
        pp.line |> push(PpHeld(kind = o.tok.kind, sym = o.tok.sym, file = place.file, offset = place.offset, line = place.line, col = place.col,
                               at = at, len = length(pp.line_text) - at, has_space = o.tok.has_space, spelling = place.spelling,
                               expanded_defined = expanded_defined))
    }
    recycle(ex, out)
}

// Starting

//! Start preprocessing `main` as `pp_start` does, with macro expansion: `pp_next_token` hands out
//! the expanded tokens, and the macros of `#include`, `#line` and `#if` lines are expanded.
//! `epoch` is the time `__DATE__`, `__TIME__` and `__TIMESTAMP__` show, seconds since 1970 in
//! UTC; -1 for now.
[arch(at="ARCHITECTURE_EXPAND.md#pp-expansion")]
def pp_expand_start(var pp : Preprocessor; var provider : PpFileProvider?; main : string; predefines : array<string>;
                    search : array<string>; epoch : int64 = -1l; system_from : int = -1) : bool {
    let ok = pp_start(pp, provider, main, predefines, search, system_from)
    var ex = new PpExpander()
    ex.epoch = epoch >= 0l ? epoch : int64(get_clock())
    ex.inv |> resize(16)
    ex.arg_call = -1
    ex.copies |> push(PpArgCopy(call = -1, k = -1, outer = 0, from_call = -1))
    let names <- [("__FILE__", PpBuiltin.file), ("__LINE__", PpBuiltin.line), ("__COUNTER__", PpBuiltin.counter),
                  ("__DATE__", PpBuiltin.date), ("__TIME__", PpBuiltin.time), ("__TIMESTAMP__", PpBuiltin.timestamp),
                  ("__INCLUDE_LEVEL__", PpBuiltin.include_level), ("__BASE_FILE__", PpBuiltin.base_file),
                  ("__FILE_NAME__", PpBuiltin.file_name), ("_Pragma", PpBuiltin.pragma), ("__FLT_EVAL_METHOD__", PpBuiltin.flt_eval_method)]
    for (entry in names) {
        ex.builtin_of |> insert(intern_name(pp.lx.flex.syms, entry._0), entry._1)
    }
    for (name in PP_QUERIES) {
        ex.builtin_of |> insert(intern_name(pp.lx.flex.syms, name), PpBuiltin.evaluated)
    }
    ex.builtin_all := ex.builtin_of
    pp.expansion = ex
    return ok
}
