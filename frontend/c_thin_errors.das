options gen2
options indenting = 4

module c_thin_errors public

require bison/bison_macro public
require math
require strings
require daslib/strings_boost
require c_thin public

//! The thin LR mode's `on_error` hook: the RD parser's text and place for a token the tables refuse, where the rules
//! of the states on the stack, the held token and the expected set tell them; elsewhere the driver's words stand.

//! The rules of state `state`, each with its dot, in words (`lhs ::= a . b`); set by `c_thin_grammar.das`.
var c_thin_state_kernel : function<(state : int) : array<string>>

//! How a wait's error is worded and placed.
enum ThinForm {
    WANTED      //!< `expected <text>, got <token>` at the token, `clang` at a bad byte
    TEXT        //!< `text` at the token
    CLOSER      //!< `text` at the token; none where the token after it, or the one before, decides
    BEFORE      //!< `text` where a token missing before the held one is placed
    SEMI        //!< the `;` of the construct `text` names
    DECLARATION //!< the `;` of a declaration, named by its place
}

//! A state one of whose rules holds `items` waits for what `text` says; `at` is the one token kind it is told for,
//! -1 for any. A wait with no text leaves the token in the driver's words.
struct ThinWait {
    items : string
    at : int = -1
    form : ThinForm
    text : string
    clang : string
}

let private DECLARATOR = "a declarator"

let private NAME_OR_GROUP = "expected identifier or '('"

let private PARAMETER = "a parameter declaration"

let private UNNAMED_ELLIPSIS = "ISO C requires a named parameter before '...'"

//! What a state waits for that takes no operand, the first that fits; a part of a rule starts at a symbol. A state
//! below the top waits for it once the symbol after its dot is read.
let C_THIN_WAITS <- [
    ThinWait(items = " DECL_START . declaration", form = ThinForm.WANTED, text = "a declaration", clang = NAME_OR_GROUP),
    ThinWait(items = " EXTENSION . declaration", form = ThinForm.WANTED, text = "a declaration", clang = NAME_OR_GROUP),
    ThinWait(items = " enum_head . enum_body", form = ThinForm.WANTED, text = "a tag name or '\{' after 'enum'", clang = "expected identifier or '\{'"),
    ThinWait(items = " . member_name", form = ThinForm.WANTED, text = "a member name", clang = "expected identifier"),
    ThinWait(items = " COMMA . strings", form = ThinForm.WANTED, text = "a string literal", clang = "expected string literal for diagnostic message in static_assert"),
    ThinWait(items = " type_name RPAREN . init_list", form = ThinForm.WANTED, text = "'\{' after a parenthesised type name"),
    ThinWait(items = " fopen . RPAREN", at = int(CTok.ELLIPSIS), form = ThinForm.TEXT, text = UNNAMED_ELLIPSIS),
    ThinWait(items = " xopen . RPAREN", at = int(CTok.ELLIPSIS), form = ThinForm.TEXT, text = UNNAMED_ELLIPSIS),
    ThinWait(items = " fopen . RPAREN", form = ThinForm.WANTED, text = PARAMETER, clang = MISSING_PARAM),
    ThinWait(items = " xopen . RPAREN", form = ThinForm.WANTED, text = PARAMETER, clang = MISSING_PARAM),
    ThinWait(items = " pcomma . ELLIPSIS", form = ThinForm.WANTED, text = PARAMETER, clang = MISSING_PARAM),
    ThinWait(items = " TYPE_START level . type_name", form = ThinForm.WANTED, text = "a type name", clang = "expected a type"),
    ThinWait(items = " LPAREN level_next . type_name COMMA", form = ThinForm.WANTED, text = "a type name", clang = "expected a type"),
    ThinWait(items = " COMMA level_next . type_name", form = ThinForm.WANTED, text = "a type name", clang = "expected a type"),
    ThinWait(items = " COMMA . init_decl", form = ThinForm.WANTED, text = DECLARATOR, clang = NAME_OR_GROUP),
    ThinWait(items = " . ndecl", form = ThinForm.WANTED, text = DECLARATOR, clang = NAME_OR_GROUP),
    ThinWait(items = " dspecs ::= specs .", at = int(CTok.COLON), form = ThinForm.TEXT),
    ThinWait(items = " dspecs ::= specs .", form = ThinForm.WANTED, text = DECLARATOR, clang = NAME_OR_GROUP),
    ThinWait(items = " spec_typedef ::= TYPEDEF_NAME .", form = ThinForm.WANTED, text = DECLARATOR, clang = NAME_OR_GROUP),
    ThinWait(items = " decl_body ::= nots . SEMI", at = int(CTok.UNKNOWN), form = ThinForm.TEXT, text = NAME_OR_GROUP),
    ThinWait(items = " do_tail . WHILE", form = ThinForm.TEXT, text = "expected 'while' in do/while loop"),
    ThinWait(items = " BREAK . SEMI", form = ThinForm.SEMI, text = "after break statement"),
    ThinWait(items = " CONTINUE . SEMI", form = ThinForm.SEMI, text = "after continue statement"),
    ThinWait(items = " expr_next RPAREN . SEMI", form = ThinForm.SEMI, text = "after do/while statement"),
    ThinWait(items = " RETURN expr . SEMI", form = ThinForm.SEMI, text = "after return statement"),
    ThinWait(items = " simple ::= expr . SEMI", form = ThinForm.SEMI, text = "after expression"),
    ThinWait(items = " cond RPAREN . SEMI", form = ThinForm.SEMI, text = "after '_Static_assert'"),
    ThinWait(items = " strings RPAREN . SEMI", form = ThinForm.SEMI, text = "after '_Static_assert'"),
    ThinWait(items = " for_part ::= expr . SEMI", form = ThinForm.TEXT, text = FOR_SEMI),
    ThinWait(items = " VA_ARG LPAREN assign_next . COMMA", form = ThinForm.BEFORE, text = "expected ','"),
    ThinWait(items = " OFFSETOF LPAREN level_next type_name . COMMA", form = ThinForm.BEFORE, text = "expected ','"),
    ThinWait(items = " STATIC_ASSERT LPAREN level_next cond . COMMA", form = ThinForm.BEFORE, text = "expected ','"),
    ThinWait(items = " TYPES_COMPATIBLE LPAREN level_next type_name . COMMA", form = ThinForm.TEXT, text = "expected ')'"),
    ThinWait(items = " QUESTION expr . COLON", form = ThinForm.TEXT, text = "expected ':'"),
    ThinWait(items = " . RBRACKET", form = ThinForm.CLOSER, text = "expected ']'"),
    ThinWait(items = " direct ::= eopen . RPAREN", at = int(CTok.IDENTIFIER), form = ThinForm.TEXT, text = "type-id cannot have a name"),
    ThinWait(items = " direct ::= eopen gmark abstract . RPAREN", at = int(CTok.IDENTIFIER), form = ThinForm.TEXT, text = "type-id cannot have a name"),
    ThinWait(items = " decl_body ::= dspecs init_decls . SEMI", form = ThinForm.DECLARATION),
    ThinWait(items = " . RPAREN", form = ThinForm.CLOSER, text = "expected ')'")]

//! What a state below the top waits for after an operand that a statement, or a clause of a `for`, starts with.
let C_THIN_STARTS <- [
    ThinWait(items = " . block_item", form = ThinForm.SEMI, text = "after expression"),
    ThinWait(items = " . block_end", form = ThinForm.SEMI, text = "after expression"),
    ThinWait(items = " . labelled", form = ThinForm.SEMI, text = "after expression"),
    ThinWait(items = " . else_labelled", form = ThinForm.SEMI, text = "after expression"),
    ThinWait(items = " . for_part", form = ThinForm.TEXT, text = FOR_SEMI),
    ThinWait(items = " . for_step", form = ThinForm.CLOSER, text = "expected ')'")]

//! The rules of a state that holds a type specifier and can take one more.
let C_THIN_TYPED = fixed_array(" specs ::= specs . spec_tag", " specs_na ::= specs_na . spec_tag", " type_specs ::= type_specs . spec_tag")

//! What ends at the top of the stack and is no operand, type name or declarator.
let C_THIN_OTHER_ENDS = fixed_array(" spec_tag ::=", " qualifier ::=", " if_stmt ::=")

//! What a parameter starts at: the RD parser raises its errors of a parameter once its declarator is read.
let C_THIN_PARAMETER = fixed_array(" popen . params", " pcomma . param")

//! What a declarator starts at that the RD parser checks, name and arrays, before it looks at the token after it.
let C_THIN_UNCHECKED = fixed_array(" . init_decl", " type_specs . abstract")

//! The keywords whose `(` a state waits for that has one spelling each: `typeof` has three.
let C_THIN_PAREN_WORDS = fixed_array(CTok.IF, CTok.FOR, CTok.WHILE, CTok.VA_ARG, CTok.OFFSETOF, CTok.TYPES_COMPATIBLE, CTok.STATIC_ASSERT)

// a rule of `kernel` holds `part`, which starts at a symbol
def private waits(kernel : array<string>; part : string) : bool {
    for (item in kernel) {
        return true if (find(" {item}", part) >= 0)
    }
    return false
}

// a rule of `kernel` holds one of `parts`
def private waits_any(kernel : array<string>; parts : string const[]) : bool {
    for (part in parts) {
        return true if (waits(kernel, part))
    }
    return false
}

// the error of wait `w` at token `held`, "" where the states do not tell it
[arch(at="ARCHITECTURE_THIN.md#c-thin-errors")]
def private waited(cp : CParser; held : int; w : ThinWait) : string {
    let k = cp.unit.toks[held].kind
    if (w.form == ThinForm.WANTED) {
        return "{c_error_where(cp.unit, held)}: {c_expected_text(cp.unit, held, w.text, w.clang)}"
    } elif (w.form == ThinForm.BEFORE) {
        return "{c_missing_place(cp.unit, held)}: {w.text}"
    } elif (w.form == ThinForm.SEMI) {
        let extraneous = has_value(SEMI_WORDS_CHECKED, w.text) && (k == int(CTok.RPAREN) || k == int(CTok.RBRACKET))
        return extraneous ? "" : c_semi_wanted(cp.unit, held, w.text)
    }
    let after_type = w.text == "expected ')'" && k >= int(CTok.TYPEDEF) && k <= int(CTok.NORETURN)
    return after_type || (w.form == ThinForm.CLOSER && k == int(CTok.SEMI)) ? "" : "{c_error_where(cp.unit, held)}: {w.text}"
}

// the rules of the state at `at` of the stack `states`
def private rules_at(states : array<int>; at : int) : array<string> => <- invoke(c_thin_state_kernel, states[at])

// how many symbols of the innermost rule of `kernel` are read: its states lie on the stack above the one it starts at
def private symbols_read(kernel : array<string>) : int {
    var least = INT_MAX
    for (item in kernel) {
        let rule = slice(item, find(item, "::=") + 3)
        least = min(least, length(split(slice(rule, 0, find(rule, " .")), " ")) - 1)
    }
    return least
}

// rule `item` with its dot one symbol on
def private past_symbol(item : string) : string {
    let dot = find(item, " . ")
    return item if (dot < 0)
    let symbol = split(slice(item, dot + 3), " ")[0]
    return "{slice(item, 0, dot)} {symbol} .{slice(item, dot + 3 + length(symbol))}"
}

// a type specifier after another one is open on the stack `states`: the RD parser has raised the clash at its keyword
[arch(at="ARCHITECTURE_THIN.md#c-thin-errors")]
def private clashed(states : array<int>) : bool {
    for (i in range(1, length(states))) {
        var inscope kernel <- rules_at(states, i - 1)
        var inscope above <- rules_at(states, i)
        return true if (waits_any(kernel, C_THIN_TYPED) && waits(above, " spec_tag ::="))
    }
    return false
}

// the error at token `held` where the `;` of the declaration open on the stack `states` is missing
[arch(at="ARCHITECTURE_THIN.md#c-thin-errors")]
def private declaration_waited(cp : CParser; held : int; states : array<int>) : string {
    for (above in range(1, length(states))) {
        let at = length(states) - above
        var inscope kernel <- rules_at(states, at)
        continue if (!waits(kernel, " decl_body ::= dspecs . init_decls"))
        var inscope around <- rules_at(states, at - 1)
        return waited(cp, held, ThinWait(form = ThinForm.TEXT, text = FOR_SEMI)) if (waits(around, " for_scope . unextended"))
        let file = waits(around, " DECL_START . declaration") || waits(around, " EXTENSION . declaration")
        return waited(cp, held, ThinWait(form = ThinForm.SEMI, text = file ? "after top level declarator" : "at end of declaration"))
    }
    return ""
}

// the error at token `held` after the qualifiers of a type name with no type specifier, which starts in the state at
// `at` of the stack `states`; before a declarator the RD parser reads on, and it asks whether `_Atomic` stands before
// the `(`, as a qualifier can that an array's size follows
[arch(at="ARCHITECTURE_THIN.md#c-thin-errors")]
def private untyped_name(cp : CParser; held : int; states : array<int>; at : int) : string {
    let k = cp.unit.toks[held].kind
    var inscope kernel <- rules_at(states, at)
    var inscope around <- rules_at(states, at - 2)
    let atomic = k != int(CTok.UNKNOWN) && waits(kernel, " atomic_open level_next . type_name")
    if (atomic || waits(kernel, " COMMA level_next . type_name") || waits(kernel, " LPAREN level_next . type_name COMMA")) {
        return "{c_error_where(cp.unit, held)}: expected a type"
    } elif (waits(around, " array ::= array_head . assignment")) {
        return ""
    } elif (k == int(CTok.RPAREN) || k == int(CTok.COMMA)) {
        return "{c_error_where(cp.unit, held)}: {IMPLICIT_INT}"
    } elif (k == int(CTok.STAR) || k == int(CTok.LPAREN) || k == int(CTok.LBRACKET) || !waits(kernel, " . type_name RPAREN")) {
        return ""
    }
    return waited(cp, held, ThinWait(form = ThinForm.CLOSER, text = "expected ')'"))
}

// the error at token `held` where the top of the stack `states` ends an operand, a type name or a declarator: what the
// innermost construct below waits for, "" where that is not all the RD parser asks there
[arch(at="ARCHITECTURE_THIN.md#c-thin-errors")]
def private waited_below(cp : CParser; held : int; states : array<int>) : string {
    var at = length(states) - 1
    var inscope kernel <- rules_at(states, at)
    let untyped = waits(kernel, " type_specs ::= type_nots .")
    let ended = find_index_if(kernel, $(item) => ends_with(item, " .")) >= 0
    return "" if (!untyped && (!ended || waits_any(kernel, C_THIN_OTHER_ENDS)))
    let unchecked = waits(kernel, " ndirect .") || waits(kernel, " direct .")
    while (at > 0) {
        at -= symbols_read(kernel)
        var inscope below <- rules_at(states, at)
        swap(kernel, below)
        return untyped_name(cp, held, states, at) if (untyped)
        let first_declared = at == length(states) - 2 && waits(kernel, " dspecs . init_decls")
        return "" if (first_declared || waits_any(kernel, C_THIN_PARAMETER) || (unchecked && waits_any(kernel, C_THIN_UNCHECKED)))
        for (w in C_THIN_STARTS) {
            return waited(cp, held, w) if (waits(kernel, w.items))
        }
        var inscope next <- [for (item in kernel); past_symbol(item)]
        for (w in C_THIN_WAITS) {
            continue if ((w.at >= 0 && w.at != cp.unit.toks[held].kind) || !waits(next, w.items))
            return w.form == ThinForm.DECLARATION ? declaration_waited(cp, held, states) : waited(cp, held, w)
        }
    }
    return ""
}

// the RD parser's error, `file:line:col: text`, where the top of the stack `states` refuses token `held`; "" where it
// is not told. `operand` and `block_end`: the state takes one
[arch(at="ARCHITECTURE_THIN.md#c-thin-errors")]
def private refusal(cp : CParser; held : int; states : array<int>; operand, block_end : bool) : string {
    return "" if (clashed(states))
    var inscope kernel <- rules_at(states, length(states) - 1)
    if (waits(kernel, " level LPAREN level type_name RPAREN .")) {
        let postfix = c_postfix_after_type_operand(cp.unit, held)
        return empty(postfix) ? waited_below(cp, held, states) : "{c_error_where(cp.unit, held)}: {postfix}"
    } elif (block_end && cp.unit.toks[held].kind == int(CTok.EOF)) {
        return "{c_error_where(cp.unit, held)}: expected '\}'"
    } elif (operand) {
        for (word in fixed_array(CTok.SIZEOF, CTok.ALIGNOF, CTok.GNU_ALIGNOF)) {
            return c_expression_wanted(cp, held, int(word)) if (waits(kernel, " {word} level . sized"))
        }
        return c_expression_wanted(cp, held, int(CTok.EOF))
    }
    for (word in C_THIN_PAREN_WORDS) {
        continue if (!waits(kernel, " {word} . LPAREN"))
        return c_lparen_wanted(cp.unit, held, int(word), waits(kernel, " do_tail WHILE . LPAREN") ? "do/while" : c_kind_name(int(word)))
    }
    for (w in C_THIN_WAITS) {
        continue if ((w.at >= 0 && w.at != cp.unit.toks[held].kind) || !waits(kernel, w.items))
        return w.form == ThinForm.DECLARATION ? declaration_waited(cp, held, states) : waited(cp, held, w)
    }
    return waited_below(cp, held, states)
}

// error `whole`, `file:line:col: text`, as the driver takes it; the driver's own words for ""
def private answer(whole : string) : BisonAnswer {
    var at = find(whole, ": ")
    peek_data(whole) $(bytes) {
        while (at > 0 && !is_number(int(bytes[at - 1]))) {
            at = find(whole, ": ", at + 1)
        }
    }
    return BisonAnswer() if (at < 0)
    let place = slice(whole, 0, at)
    let col = rfind(place, ":")
    let line = rfind(slice(place, 0, col), ":")
    return BisonAnswer(text = slice(whole, at + 2), line = to_int(slice(place, line + 1, col)), col = to_int(slice(place, col + 1)), file = slice(place, 0, line))
}

//! The `on_error` hook, called once the tables have refused the token held.
[arch(at="ARCHITECTURE_THIN.md#c-thin-errors"), cold_path]
def c_thin_on_error(p : CThinParser; r : BisonRefusal; expected : block<() : array<int>>) : BisonAnswer {
    let held = r.term == r.eof ? p.lexer.cp.last : p.lexer.tok.index
    var inscope want <- invoke(expected)
    var operand, block_end = false
    for (term in want) {
        operand ||= r.names[term] == "INT_CONSTANT"
        block_end ||= r.names[term] == "RBRACE"
    }
    return answer(refusal(p.lexer.cp, held, r.states, operand, block_end))
}
