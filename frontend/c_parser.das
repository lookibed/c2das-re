options gen2
options indenting = 4

module c_parser public

require math
require strings
require c_ast public

//! What a name means in the ordinary name space where the parser stands: nothing, an ordinary
//! identifier, or a typedef name.
enum CBinding {
    NONE
    ORDINARY
    TYPEDEF
}

//! The typedef-name table: each symbol's binding now, one word per symbol (`C_SCOPE_KIND`), and an
//! undo log of the words a scope's close rolls back to its mark, so a lookup is one index.
struct CScopes {
    word : array<int>
    undo : array<tuple<sym : int; was : int>>
    marks : array<int>
}

//! The parser over one unit's tokens, building `ast`. The first error stops it: `failed` is set,
//! `err` holds `file:line:col: what` and the cursor stays at the end.
struct CParser {
    unit : CUnit
    ast : CAst
    scopes : CScopes
    pos : int
    last : int          //!< the index of the EOF token
    depth : int         //!< the nesting the parser is in, bounded by `C_MAX_DEPTH`
    operators : array<int>  //!< the tokens of the binary operators waiting for their right operand, of every `binary` running
    operands : array<int>   //!< the operands waiting for their operator, of every `binary` running
    failed : bool
    failed_at : int     //!< the token the parser's first error stands at; -1 for an error the reader met
    held_at : int       //!< the token the read's error (`unit.err`) belongs to (`unit.err_at`, else the EOF), -1 after a clean read
    decl_start : int    //!< the first token of the external declaration being read
    body_at : int       //!< the `{` of the function body being read, -1 outside one
    items : array<int>  //!< per compound statement open in that body, outermost first: the first token of its item being read
    prefix : bool       //!< reading the constructs complete before the first error again (`c_parse_prefix`)
    param_word : int    //!< the refused word of the parameter specifiers just read (`c_parameter_word_with`), 0 for none or once the parameter list took it - no parameter's word stands at token 0
    read_by_lr : bool   //!< the last unit read was the LR grammar's (`c_lr_unit_of`), not `c_unit`
    open_nodes : table<int; bool>   //!< in a prefix (`c_parse_prefix`), each call, subscript, parenthesized expression, initializer list and array declarator its end closes: a construct clang's Sema has not read
    cut : int2          //!< at the first error, the tokens before `cut.x` the constructs complete then, before `cut.y` the tokens the parser took
    err : string
    refusal : string    //!< the first refusal of a construct read whole, raised at the unit's end unless an error comes first
    int128_names : int2 //!< `__int128_t` and `__uint128_t`, typedef names of a refused type
    msvc : bool         //!< the unit is read for the msvc target (`c_parser_open_text`'s `msvc`)
    prototype_bindings : array<int2>    //!< each prototype scope's bindings at its close, (symbol, binding - `C_PROTOTYPE_ENUMERATOR` for an enumerator's), a run per function declarator
    attribute_values : table<int; int>  //!< per argument of an `aligned` or `vector_size` attribute, its first token: the expression clang's parser reads there
    hint_values : table<int; int>       //!< per loop option whose count clang's parser reads as an expression (`PpLoopOption.expr_first`), the expression's node
    hint_conflicts : table<int; tuple<annot : int; col : int; text : string>> //!< per loop whose hints' options disagree, its `for`, `while` or `do` token: their check's error, raised once the loop is read
    hinted_loops : table<int; int2>     //!< per loop whose hints hold such a count, its `for`, `while` or `do` token: the hints' annotation tokens, first and past the last, checked once the builder has the counts' values
    fp : CFpOptions                     //!< the floating-point options in force at the cursor
    fp_pushed : array<CFpOptions>       //!< `#pragma float_control`'s stack of options, pushed and popped at file scope
    fp_eval_set : bool                  //!< a `#pragma clang fp eval_method` acted on in a scope still open (clang's last eval-method pragma place is valid)
    fp_states : array<CFpOptions>       //!< the options of each place `fp_at` names; the first, the default
    fp_at : table<int; int>             //!< per compound statement's `{` and external declaration's first token read under options other than the default, its `fp_states` entry
    fp_state : int                      //!< the `fp_states` entry `fp` is, -1 once a pragma changed it
}

//! clang's floating-point options in force at a place of the unit (its `FPOptions`), as the
//! floating-point pragmas set them (`ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp-state`).
struct CFpOptions {
    contract : PpFpContract     //!< `unset`: C's default, on
    reassociate : bool
    reciprocal : bool
    no_signed_zeros : bool  //!< with `no_nans`, `no_infs` and `approx_func`, what `float_control(precise, off)` sets and `(precise, on)` clears
    no_nans : bool
    no_infs : bool
    approx_func : bool
    exceptions : PpFpExceptions //!< the exception mode a pragma gave; `unset`: strict under `fenv_access`, else ignore (`c_fp_exceptions`)
    eval_method : PpFpEval      //!< `unset`: the target's, source
    fenv_access : bool
    cx_limited_range : bool
    round : PpFpRound           //!< `#pragma STDC FENV_ROUND`'s mode; `unset`: clang's default, dynamic, which it reads as to-nearest unless `fenv_access`
}

//! The exception mode options `o` give (clang's `FPOptions::getExceptionMode`): the one a pragma set,
//! else strict under `FENV_ACCESS ON` and ignore without it.
def c_fp_exceptions(o : CFpOptions) : PpFpExceptions {
    return o.exceptions if (o.exceptions != PpFpExceptions.unset)
    return o.fenv_access ? PpFpExceptions.strict : PpFpExceptions.ignore
}

//! The floating-point options the builder reads at token `tok`, a compound statement's `{` or an
//! external declaration's first token (`CParser.fp_at`).
def c_fp_at(p : CParser; tok : int) : CFpOptions => p.fp_states[p.fp_at?[tok] ?? 0]

//! The deepest nesting the parser takes, in levels (`ARCHITECTURE_PARSER.md` section 19 lists what
//! opens one); past it the input is refused. 256 levels of the costliest form fit a 256 KiB stack
//! with a third to spare, the stack a caller of the parser gives it.
let C_MAX_DEPTH = 256

//! The deepest expression the parser takes, in nodes on its longest path from the root to a leaf
//! (`ARCHITECTURE_PARSER.md#c-expression-depth`); a deeper one is refused where its node is made.
let C_MAX_EXPR_DEPTH = 512

//! Per node kind, the fields an expression's depth counts: bit 0 the kind is an expression, bit
//! `f` field `f` (`a`, `b`, `c` as 1, 2, 3) is a node, `EXPR_LIST` that `b` is a list.
let private EXPR_FIELDS <- expr_fields()

let private EXPR_LIST = 1 << 6

def private expr_fields() : array<int> {
    var fields : array<int>
    fields |> reserve(length(NODE_FORMS))
    for (i in range(length(NODE_FORMS))) {
        var bits = 0
        if (i <= int(CNode.TYPES_COMPATIBLE)) {
            bits = 1
            peek_data(NODE_FORMS[i]._1) $(roles) {
                for (f in range(1, 4)) {
                    bits |= int(roles[f]) == 'n' ? 1 << f : int(roles[f]) == 'l' ? 1 << (f + 4) : 0
                }
            }
        }
        fields |> push(bits)
    }
    return <- fields
}

//! A `prototype_bindings` entry's binding for an enumerator a parameter's type declared: an ordinary
//! name a definition's body binds again as an enumerator (`c_parameters_declare`).
let C_PROTOTYPE_ENUMERATOR = int(CBinding.TYPEDEF) + 1

//! A `CScopes.word`'s fields: the symbol's `CBinding` in the bits of `C_SCOPE_KIND`, `C_SCOPE_ENUMERATOR` set for
//! an enumerator's binding, its `CScopeClass` from bit `C_SCOPE_CLASS` (UNKNOWN is the bit `C_SCOPE_UNKNOWN`),
//! `C_SCOPE_FUNCTION` set where the declaration gives the name a function type, and from bit `C_SCOPE_LEVEL` on the
//! scope depth that made the binding; kind 0 for unbound.
let C_SCOPE_KIND = 3
let C_SCOPE_ENUMERATOR = 4
let C_SCOPE_CLASS = 3
let C_SCOPE_UNKNOWN = 32
let C_SCOPE_FUNCTION = 64
let C_SCOPE_FACTS = C_SCOPE_UNKNOWN | C_SCOPE_FUNCTION
let C_SCOPE_LEVEL = 7

//! `storage_set` bits beside the storage classes, a word's `C_SCOPE_FACTS` shifted: a specifier names a function
//! type, or a type the parser cannot tell a function's or an object's - a typedef name's word or a `typeof` (`c_typeof_facts`).
let C_SPEC_UNKNOWN = C_SCOPE_UNKNOWN << 8
let C_SPEC_FUNCTION = C_SCOPE_FUNCTION << 8
let C_SPEC_FACTS = C_SCOPE_FACTS << 8

//! What a binding's declaration is to a later declaration of its name in the same scope (C17 6.7p3, clang's
//! storage-class pairs): set by a parameter and by a block's declaration of an object.
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
enum CScopeClass {
    OTHER           //!< a typedef, an enumerator, a function, or a name a file-scope declaration binds
    AUTOMATIC       //!< a parameter, or a block's object without `static` or `extern`
    LOCAL_STATIC    //!< a block's `static` object
    BLOCK_EXTERN    //!< a block's `extern` object
    UNKNOWN = 4     //!< a name whose type is a `typeof` the parser cannot tell a function's or an object's: it clashes by kind only
}

//! Open a scope: the bindings made from now on end at its close.
def c_scope_open(var p : CParser) {
    p.scopes.marks |> push(length(p.scopes.undo))
}

//! Close the innermost scope: every binding made in it is undone.
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def c_scope_close(var p : CParser) {
    let mark = p.scopes.marks[length(p.scopes.marks) - 1]
    p.scopes.marks |> pop()
    var at = length(p.scopes.undo) - 1
    while (at >= mark) {
        p.scopes.word[p.scopes.undo[at].sym] = p.scopes.undo[at].was
        at--
    }
    p.scopes.undo |> resize(mark)
}

// the typedef-name table grown to hold symbol `sym`
[cold_path]
def private scopes_grow(var p : CParser; sym : int) {
    p.scopes.word |> resize(sym + 256)
}

//! Bind symbol `sym` as `binding` of class `cls` in the innermost scope; -1 binds nothing.
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def c_declare(var p : CParser; sym : int; binding : CBinding; cls : CScopeClass = CScopeClass.OTHER) {
    return if (sym < 0)
    if (sym >= length(p.scopes.word)) {
        scopes_grow(p, sym)
    }
    p.scopes.undo |> push((sym = sym, was = p.scopes.word[sym]))
    p.scopes.word[sym] = (length(p.scopes.marks) << C_SCOPE_LEVEL) | (int(cls) << C_SCOPE_CLASS) | int(binding)
}

//! Bind symbol `sym` as `binding` of a function type in the innermost scope; -1 binds nothing.
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def c_declare_function(var p : CParser; sym : int; binding : CBinding) {
    c_declare(p, sym, binding)
    function_marked(p, sym)
}

// the binding of symbol `sym` the innermost scope just made marked as of a function type; -1 marks nothing
def private function_marked(var p : CParser; sym : int) {
    if (sym >= 0) {
        p.scopes.word[sym] |= C_SCOPE_FUNCTION
    }
}

//! Bind symbol `sym` as an enumerator in the innermost scope.
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def c_declare_enumerator(var p : CParser; sym : int) {
    c_declare(p, sym, CBinding.ORDINARY)
    p.scopes.word[sym] |= C_SCOPE_ENUMERATOR
}

//! clang's redefinition error of symbol `sym` declared as `binding` of class `cls` - an enumerator when
//! `enumerator` - where a declaration of the innermost scope binds it as another kind, an enumerator
//! where one binds it at all, or a declaration whose class clashes with `cls` (`classes_clash`); "" for none.
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def c_redefinition(var p : CParser; sym : int; binding : CBinding; enumerator : bool; cls : CScopeClass = CScopeClass.OTHER) : string {
    return "" if (!bound_here(p, sym) || (!enumerator && !clashes(p, sym, binding, cls)))
    let name = c_symbol_text(p.unit, sym)
    if (enumerator) {
        return (p.scopes.word[sym] & C_SCOPE_ENUMERATOR) != 0 ? "redefinition of enumerator '{name}'" : "redefinition of '{name}'"
    }
    return c_declaration_redefinition(p, sym, binding, cls, name)
}

//! `c_redefinition` of a declaration's symbol `sym`, spelled `name`, declared as `binding` of class `cls`.
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def c_declaration_redefinition(p : CParser; sym : int; binding : CBinding; cls : CScopeClass; name : string) : string {
    return "" if (!bound_here(p, sym) || !clashes(p, sym, binding, cls))
    let was = scope_class(p.scopes.word[sym])
    return c_kind_redefinition(name) if (c_redefines_kind(p, sym, binding) || was == CScopeClass.OTHER || cls == CScopeClass.OTHER)
    return "non-static declaration of '{name}' follows static declaration" if (was == CScopeClass.LOCAL_STATIC && cls != CScopeClass.LOCAL_STATIC)
    return "static declaration of '{name}' follows non-static declaration" if (was == CScopeClass.BLOCK_EXTERN && cls == CScopeClass.LOCAL_STATIC && !p.msvc)
    return "non-extern declaration of '{name}' follows extern declaration" if (was == CScopeClass.BLOCK_EXTERN)
    return "extern declaration of '{name}' follows non-extern declaration" if (cls == CScopeClass.BLOCK_EXTERN)
    return "redefinition of '{name}'"
}

// the class of a binding whose table word is `word`
def private scope_class(word : int) : CScopeClass {
    let cls = (word >> C_SCOPE_CLASS) & 7
    return cls == int(CScopeClass.UNKNOWN) ? CScopeClass.UNKNOWN : cls == int(CScopeClass.AUTOMATIC) ? CScopeClass.AUTOMATIC : cls == int(CScopeClass.LOCAL_STATIC) ? CScopeClass.LOCAL_STATIC : cls == int(CScopeClass.BLOCK_EXTERN) ? CScopeClass.BLOCK_EXTERN : CScopeClass.OTHER
}

// the innermost scope, which binds symbol `sym` already (`bound_here`), binds it as an enumerator, as another kind
// than `binding`, or with a class that clashes with `cls`
def private clashes(p : CParser; sym : int; binding : CBinding; cls : CScopeClass) : bool =>
    c_redefines_kind(p, sym, binding) || classes_clash(scope_class(p.scopes.word[sym]), cls)

// a declaration of class `now` refused where the scope binds its name as the same kind with class `was`: only two
// functions, two declarations at file scope or two block `extern` objects name one entity twice
def private classes_clash(was, now : CScopeClass) : bool =>
    was != CScopeClass.UNKNOWN && now != CScopeClass.UNKNOWN && (was != now || was == CScopeClass.AUTOMATIC || was == CScopeClass.LOCAL_STATIC)

//! The class a declaration binds a declarator's name with where the parser stands, its specifiers holding the
//! storage classes of set `storage` (`storage_set`), its declarator's type facts `facts` (`c_type_facts`).
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def c_declaration_class(p : CParser; storage : int; facts : int) : CScopeClass {
    return CScopeClass.UNKNOWN if (facts == C_SPEC_UNKNOWN)
    return CScopeClass.OTHER if (empty(p.scopes.marks) || facts == C_SPEC_FUNCTION || (storage & 1) != 0)
    return CScopeClass.BLOCK_EXTERN if ((storage & (1 << (int(CTok.EXTERN) - int(CTok.TYPEDEF)))) != 0)
    return (storage & (1 << (int(CTok.STATIC) - int(CTok.TYPEDEF)))) != 0 ? CScopeClass.LOCAL_STATIC : CScopeClass.AUTOMATIC
}

// symbol `sym` bound as `binding` of class `cls` - of a function type when `is_function` - in the innermost scope, unless the scope binds it already as an
// enumerator, as another kind or with a class that clashes: then true and nothing bound, so `c_redefinition` words
// the error from the unchanged table
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def private declare_checked(var p : CParser; sym : int; binding : CBinding; cls : CScopeClass; is_function : bool) : bool {
    return true if (bound_here(p, sym) && clashes(p, sym, binding, cls))
    c_declare(p, sym, binding, cls)
    if (is_function) {
        function_marked(p, sym)
    }
    return false
}

// symbol `sym` bound as an enumerator in the innermost scope, unless `check` and the scope binds it already: then
// true and nothing bound, so `c_redefinition` words the error from the unchanged table
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def private enumerator_checked(var p : CParser; sym : int; check : bool) : bool {
    return false if (sym < 0)
    if (sym >= length(p.scopes.word)) {
        scopes_grow(p, sym)
    }
    let was = p.scopes.word[sym]
    let now = (length(p.scopes.marks) << C_SCOPE_LEVEL) | int(CBinding.ORDINARY) | C_SCOPE_ENUMERATOR
    return true if (check && (was & C_SCOPE_KIND) != 0 && (was >> C_SCOPE_LEVEL) == (now >> C_SCOPE_LEVEL))
    p.scopes.undo |> push((sym = sym, was = was))
    p.scopes.word[sym] = now
    return false
}

//! An old-style definition's name `sym` bound as an ordinary identifier in the innermost scope before its parameter
//! scope opens - unless the scope binds it already as another kind, whose binding its declaration list then reads as
//! clang reads it, the redefinition raised after the list (`c_old_style_redefinition`).
[arch(at="ARCHITECTURE_PARSER.md#c-definitions"), cold_path]
def c_old_style_bind(var p : CParser; sym : int) {
    if (!c_redefines_kind(p, sym, CBinding.ORDINARY)) {
        c_declare_function(p, sym, CBinding.ORDINARY)
    }
}

//! clang's redefinition error of an old-style definition's name `sym`, raised once its declaration list is read
//! (clang reads the list first): the name's binding in the scope around the parameter scope - its value before the
//! list rebound it in the parameter scope, from that scope's undo log - another kind than an ordinary identifier's,
//! or an enumerator's; "" for none.
[arch(at="ARCHITECTURE_PARSER.md#c-definitions"), cold_path]
def c_old_style_redefinition(var p : CParser; sym : int) : string {
    return "" if (sym < 0 || sym >= length(p.scopes.word))
    let outer = length(p.scopes.marks) - 1
    var word = p.scopes.word[sym]
    for (at in range(p.scopes.marks[outer], length(p.scopes.undo))) {
        if (p.scopes.undo[at].sym == sym) {
            word = p.scopes.undo[at].was
            break
        }
    }
    let here = (word & C_SCOPE_KIND) != 0 && (word >> C_SCOPE_LEVEL) == outer
    return here && (word & (C_SCOPE_KIND | C_SCOPE_ENUMERATOR)) != int(CBinding.ORDINARY) ? c_kind_redefinition(c_symbol_text(p.unit, sym)) : ""
}

//! The parameter scope of the old-style definition whose function declarator is `f`, once its declaration list is
//! read, closed and opened again at the same level with only the names of the identifier list bound, as ordinary
//! identifiers: what else the list bound - an enumerator - ends with the list, as clang reads it.
[arch(at="ARCHITECTURE_PARSER.md#c-definitions"), cold_path]
def c_old_style_rescope(var p : CParser; f : int) {
    c_scope_close(p)
    c_scope_open(p)
    var listed = p.ast.nodes[f].b
    while (listed >= 0) {
        c_declare(p, p.ast.nodes[listed].a, CBinding.ORDINARY, CScopeClass.AUTOMATIC)
        listed = p.ast.nodes[listed].next
    }
}

//! the innermost scope binds symbol `sym` already, as an enumerator or as another kind than `binding`
def c_redefines_kind(p : CParser; sym : int; binding : CBinding) : bool =>
    bound_here(p, sym) && (p.scopes.word[sym] & (C_SCOPE_KIND | C_SCOPE_ENUMERATOR)) != int(binding)

//! clang's error where a declaration binds `name` as another kind than the innermost scope binds it
def c_kind_redefinition(name : string) : string => "redefinition of '{name}' as different kind of symbol"

//! clang's redefinition error of the parameter named by token `t` (-1: none) where the innermost scope, a
//! prototype's, binds the name already - as a parameter or as an enumerator of an earlier parameter's type;
//! "" for none.
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def c_parameter_redefinition(p : CParser; t : int) : string =>
    t >= 0 && bound_here(p, p.unit.toks[t].sym) ? "redefinition of parameter '{c_spelling(p.unit, t)}'" : ""

//! The refused word of a prototype parameter's specifiers clang names first - Sema's ActOnParamDeclarator checks
//! the storage class other than `register`, then `_Thread_local`, then `inline`, then `_Noreturn`, each at its
//! first word - once word token `t` follows the refused words whose first is `word` (0 or -1: none). Called only
//! where such a word is read.
[arch(at="ARCHITECTURE_PARSER.md#c-declarations"), cold_path]
def c_parameter_word_with(p : CParser; word, t : int) : int {
    return t if (word <= 0)
    let kt = p.unit.toks[t].kind
    let kw = p.unit.toks[word].kind
    let ct = kt <= int(CTok.AUTO) ? 0 : kt == int(CTok.THREAD_LOCAL) ? 1 : kt == int(CTok.INLINE) ? 2 : 3
    let cw = kw <= int(CTok.AUTO) ? 0 : kw == int(CTok.THREAD_LOCAL) ? 1 : kw == int(CTok.INLINE) ? 2 : 3
    return ct < cw ? t : word
}

//! the repo's error at a parameter's refused specifier word `t` (`c_parameter_word_with`)
def c_parameter_word_text(p : CParser; t : int) : string =>
    "expected 'register' as a parameter's storage class, got '{c_spelling(p.unit, t)}'"

//! clang's redefinition error of identifier-list name `sym` where the list from node `head` names it
//! already; "" for none.
def c_identifier_list_redefinition(var p : CParser; head, sym : int) : string {
    var at = head
    while (at >= 0) {
        return "redefinition of parameter '{c_symbol_text(p.unit, sym)}'" if (p.ast.nodes[at].a == sym)
        at = p.ast.nodes[at].next
    }
    return ""
}

// symbol `sym` is bound by a declaration of the innermost scope
def private bound_here(p : CParser; sym : int) : bool =>
    sym >= 0 && sym < length(p.scopes.word) && (p.scopes.word[sym] & C_SCOPE_KIND) != 0 && (p.scopes.word[sym] >> C_SCOPE_LEVEL) == length(p.scopes.marks)

//! What symbol `sym` means where the parser stands.
def c_binding(p : CParser; sym : int) : CBinding {
    let kind = sym >= 0 && sym < length(p.scopes.word) ? p.scopes.word[sym] & C_SCOPE_KIND : 0
    return kind == int(CBinding.TYPEDEF) ? CBinding.TYPEDEF : kind == int(CBinding.ORDINARY) ? CBinding.ORDINARY : CBinding.NONE
}

//! A `prototype_bindings` entry's binding for a symbol whose table word is `word`: `C_PROTOTYPE_ENUMERATOR` for an
//! enumerator's, else its `CBinding`.
def c_prototype_binding(word : int) : int => (word & C_SCOPE_ENUMERATOR) != 0 ? C_PROTOTYPE_ENUMERATOR : word & C_SCOPE_KIND

//! Symbol `sym` names a typedef where the parser stands.
def c_is_typedef(p : CParser; sym : int) : bool => sym >= 0 && sym < length(p.scopes.word) && (p.scopes.word[sym] & C_SCOPE_KIND) == int(CBinding.TYPEDEF)

//! Open the parser over the tokens of `text`, named `name`, with an empty tree and the typedef
//! names clang declares before every unit of the dialect (`msvc` for the Windows triple, else
//! Linux): `__builtin_va_list`, `__builtin_ms_va_list`, `__int128_t`, `__uint128_t`,
//! `__NSConstantString`, and under msvc `size_t`, its numbers read with the Microsoft suffixes;
//! false when the read stopped at an error, which the parse raises where clang's compile meets it.
def c_parser_open_text(var p : CParser; text, name : string; msvc : bool = false) : bool =>
    parser_reset(p, c_tokens_of_text(p.unit, text, name, msvc), msvc)

//! Open the parser as `c_parser_open_text` does, over the C source `main` read through `provider`
//! and preprocessed with macro expansion (`c_tokens_expand`); the folders of `search` from
//! `system_from` on are system ones (`-isystem`), none for -1.
def c_parser_open_source(var p : CParser; var provider : PpFileProvider?; main : string; predefines, search : array<string>;
                         msvc : bool = false; epoch : int64 = -1l; features_path : string = ""; system_from : int = -1) : bool =>
    parser_reset(p, c_tokens_expand(p.unit, provider, main, predefines, search, epoch, features_path, system_from), msvc)

//! the parser reset over the tokens just read, `clean` when they hold no error
def private parser_reset(var p : CParser; clean, msvc : bool) : bool {
    p.ast.nodes |> clear()
    p.ast.nodes |> reserve(length(p.unit.toks))
    p.scopes.word |> clear()
    p.scopes.undo |> clear()
    p.scopes.marks |> clear()
    p.pos = 0
    p.last = length(p.unit.toks) - 1
    p.depth = 0
    p.operators |> clear()
    p.operands |> clear()
    p.prototype_bindings |> clear()
    p.param_word = 0
    p.attribute_values |> clear()
    p.hint_values |> clear()
    p.hinted_loops |> clear()
    p.fp = CFpOptions()
    p.fp_pushed |> clear()
    p.fp_eval_set = false
    p.fp_states |> clear()
    p.fp_states |> push(CFpOptions())
    p.fp_at |> clear()
    p.fp_state = 0
    p.hint_conflicts |> clear()
    p.failed = false
    p.failed_at = -1
    p.err = ""
    p.held_at = clean ? -1 : p.unit.err_at >= 0 ? p.unit.err_at : p.last
    p.decl_start = 0
    p.body_at = -1
    p.items |> clear()
    p.open_nodes |> clear()
    p.cut = int2(0, 0)
    for (builtin in fixed_array("__builtin_va_list", "__builtin_ms_va_list", "__NSConstantString")) {
        c_declare(p, c_symbol(p.unit, builtin), CBinding.TYPEDEF)
    }
    p.int128_names = int2(c_symbol(p.unit, "__int128_t"), c_symbol(p.unit, "__uint128_t"))
    c_declare(p, p.int128_names.x, CBinding.TYPEDEF)
    c_declare(p, p.int128_names.y, CBinding.TYPEDEF)
    p.msvc = msvc
    if (msvc) {
        c_declare(p, c_symbol(p.unit, "size_t"), CBinding.TYPEDEF)
    }
    return clean
}

def private kind(p : CParser) : int => p.unit.toks[p.pos].kind

def private kind_at(p : CParser; ahead : int) : int => p.unit.toks[min(p.pos + ahead, p.last)].kind

def private sym(p : CParser) : int => p.unit.toks[p.pos].sym

//! the first error, `text`, raised at token `at` with the cursor where it stands: the read's error
//! instead once the cursor reached the token the read stopped at, as clang's lexer meets that error
//! before its parser takes the token; the complete constructs kept in `cut`
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-first-error")]
def private failure(var p : CParser; at : int; text : string) {
    let held = p.held_at >= 0 && p.pos >= p.held_at
    p.failed = true
    p.failed_at = held ? -1 : at
    p.err = held ? p.unit.err : text
    p.cut = int2(empty(p.items) ? p.decl_start : p.items[length(p.items) - 1], p.pos)
}

//! the first error, at the cursor's token; the cursor moves to the end so every loop stops
def private stop(var p : CParser; what : string) {
    if (!p.failed) {
        failure(p, p.pos, "{c_error_where(p.unit, p.pos)}: {what}")
    }
    p.pos = p.last
}

//! malformed input: what the parser expected and the token it met; a bad byte (`CTok.UNKNOWN`)
//! is clang's parser's error, `clang` its text where it is not `expected <what>`
def private fail(var p : CParser; expected : string; clang : string = "") {
    if (kind(p) == int(CTok.UNKNOWN)) {
        stop(p, c_expected_text(p.unit, p.pos, expected, clang))
        return
    }
    let at_end = expected == "a declarator" ? c_tag_definition_at_end(p, p.pos) : ""
    if (!empty(at_end)) {
        if (!p.failed) {
            failure(p, p.pos, at_end)
        }
        p.pos = p.last
        return
    }
    stop(p, c_expected_text(p.unit, p.pos, expected, clang))
}

//! The text of the error at token `t` where `expected` is wanted: that and the token met, at a bad byte `clang`,
//! clang's text, or where that is empty what is wanted alone.
[cold_path]
def c_expected_text(unit : CUnit; t : int; expected, clang : string) : string {
    let k = unit.toks[t].kind
    return empty(clang) ? "expected {expected}" : clang if (k == int(CTok.UNKNOWN))
    let got = k == int(CTok.EOF) ? "end of input" : "'{c_spelling(unit, t)}'"
    return "expected {expected}, got {got}"
}

//! the `;` that ends a construct at the cursor taken
def private take_semi(var p : CParser; after : string) {
    take_ending(p, CTok.SEMI, after)
}

//! the punctuator `k` that ends the construct `after` names at the cursor taken; at a bad byte clang's
//! error `expected '<k>' <after>` where clang places a missing token, elsewhere `take`'s
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi")]
def private take_ending(var p : CParser; k : CTok; after : string) {
    if (kind(p) == int(CTok.UNKNOWN) && p.pos > 0) {
        missing(p, "expected '{c_kind_name(int(k))}' {after}")
        return
    }
    take(p, k, after)
}

//! The place and text of clang's error for the `;` that ends the construct `after` names (`after
//! expression`, `at end of declaration`, ...) missing before token `t`: a `)` or `]` right before a
//! `;` is `extraneous ')' before ';'` at it where clang's `ExpectAndConsumeSemi` ends the construct, a
//! `,` or `:` is taken for a mistyped `;` at its own place, any other token wants the `;` where clang
//! places a missing token (`c_missing_place`).
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_missing_semi(unit : CUnit; t : int; after : string) : string {
    let k = unit.toks[t].kind
    let extraneous = has_value(SEMI_WORDS_CHECKED, after) && (k == int(CTok.RPAREN) || k == int(CTok.RBRACKET))
    return "{c_where(unit, t)}: extraneous '{c_kind_name(k)}' before ';'" if (extraneous && unit.toks[t + 1].kind == int(CTok.SEMI))
    return c_semi_wanted(unit, t, after)
}

//! `c_missing_semi` from token `t` alone: its error where no `extraneous` closer is in question.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_semi_wanted(unit : CUnit; t : int; after : string) : string {
    let k = unit.toks[t].kind
    let at = k == int(CTok.COMMA) || k == int(CTok.COLON) ? c_where(unit, t) : c_missing_place(unit, t)
    return "{at}: expected ';' {after}"
}

//! The place and text of clang's error where the `;` that ends the declaration or construct `after` names
//! (`take_semi`'s words) is missing before token `t`: an `=` after a typedef's declarator is
//! `illegal initializer` at its name; after the first declarator of a file-scope declaration, a function's
//! with no asm label, a `{` is the definition clang reads there - under `typedef` its error at that
//! keyword -, and a token that starts no declaration specifier is `FN_BODY` at it, as clang wants a body
//! there; else `c_missing_semi`.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_semi_missed(p : CParser; t : int; after : string) : string {
    let unended = c_tag_definition_unended(p, t - 1)
    return unended if (!empty(unended))
    let file = after == "after top level declarator"
    let d = file || after == "at end of declaration" ? declarator_before(p) : int2(-1, 0)
    let k = p.unit.toks[t].kind
    let name = d.x >= 0 && k == int(CTok.ASSIGN) ? c_declarator_name_tok(p.ast, d.x) : -1
    if (name >= 0 && c_is_typedef(p, p.unit.toks[name].sym)) {
        return "{c_where(p.unit, name)}: illegal initializer (only variables can be initialized)"
    } elif (!file || d.x < 0 || d.y != 0 || c_name_function(p.ast, d.x) < 0 || !first_declarator(p, d.x)) {
        return c_missing_semi(p.unit, t, after)
    } elif (k == int(CTok.LBRACE)) {
        var at = p.decl_start
        while (at < t && p.unit.toks[at].kind != int(CTok.TYPEDEF)) {
            at++
        }
        return at < t ? "{c_where(p.unit, at)}: function definition declared 'typedef'" : c_missing_semi(p.unit, t, after)
    } elif (!((k >= int(CTok.CONST) && k <= int(CTok.NORETURN)) || k == int(CTok.STATIC_ASSERT) || type_starts_at(p, t))) {
        return "{c_error_where(p.unit, t)}: {FN_BODY}"
    }
    return c_missing_semi(p.unit, t, after)
}

// the declarator the nodes made last end with and 1 in `y` when an asm label follows it: an init-declarator's, made
// last; else the declarator node made last past attributes and an asm label, which the LR grammar makes once the
// declarator is read whole; -1 when an initializer or no declarator ends them
def private declarator_before(p : CParser) : int2 {
    var at = length(p.ast.nodes) - 1
    if (at >= 0 && p.ast.nodes[at].kind == CNode.INIT_DECL) {
        return int2(p.ast.nodes[at].a, p.ast.nodes[at].c >= 0 ? 1 : 0)
    }
    var limit = p.last
    var labelled = 0
    while (at >= 0) {
        let n = p.ast.nodes[at]
        if (n.tok < limit && (n.kind == CNode.ATTRIBUTE || n.kind == CNode.ASM_LABEL)) {
            limit = n.tok
            labelled = n.kind == CNode.ASM_LABEL ? 1 : labelled
        } elif (n.tok < limit) {
            let declarator = n.kind == CNode.D_NAME || n.kind == CNode.D_POINTER || n.kind == CNode.D_ARRAY || n.kind == CNode.D_FUNCTION || n.kind == CNode.D_PAREN
            return int2(declarator ? at : -1, labelled)
        }
        at--
    }
    return int2(-1, labelled)
}

// declarator node `d` belongs to the first init-declarator of the external declaration being read: no init-declarator
// made before it starts in that declaration
def private first_declarator(p : CParser; d : int) : bool {
    var at = d - 1
    while (at >= 0 && p.ast.nodes[at].tok >= p.decl_start) {
        return false if (p.ast.nodes[at].kind == CNode.INIT_DECL)
        at--
    }
    return true
}

//! The place and text of clang's error for the `:` of the `case` or `default` label `after` names (`after
//! 'case'`) missing before token `t`: a `;` there is taken for a mistyped `:` at its own place, any other
//! token wants the `:` where clang places a missing token (`c_missing_place`).
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_missing_label_colon(unit : CUnit; t : int; after : string) : string {
    let at = unit.toks[t].kind == int(CTok.SEMI) ? c_where(unit, t) : c_missing_place(unit, t)
    return "{at}: expected ':' {after}"
}

//! The place and text of clang's error where a `(` is missing at token `t`: `clang` itself at `t` when it is a
//! text (`expected 'volatile', 'inline', 'goto', or '('` after an asm statement's keyword); after `if`, `switch`,
//! `for`, `while` (`clang` "do/while" for a `do`'s), `typeof` as spelled, `__builtin_va_arg`, `__builtin_offsetof`
//! `expected '(' after '<keyword>'` at `t`, after an asm label's keyword `expected '(' after 'asm'`; after
//! `__attribute__` `expected '(' after 'attribute'`, after `_Alignas` or `__builtin_types_compatible_p`
//! `expected '('`, where clang places a missing token; else `expected '('` at `t`.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_missing_lparen(p : CParser; t : int; clang : string) : string {
    return "{c_error_where(p.unit, t)}: {clang}" if (starts_with(clang, "expected "))
    let k = t > 0 ? p.unit.toks[t - 1].kind : int(CTok.EOF)
    return c_lparen_wanted(p.unit, t, k, clang == "do/while" ? clang : t > 0 ? c_spelling(p.unit, t - 1) : "")
}

//! `c_missing_lparen` from token `t` alone: `k` is the kind of the keyword the `(` belongs to, `word` what the error
//! calls it.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_lparen_wanted(unit : CUnit; t, k : int; word : string) : string {
    if (k == int(CTok.ATTRIBUTE)) {
        return "{c_missing_place(unit, t)}: expected '(' after 'attribute'"
    } elif (k == int(CTok.ALIGNAS) || k == int(CTok.TYPES_COMPATIBLE)) {
        return "{c_missing_place(unit, t)}: expected '('"
    }
    let named = (k == int(CTok.IF) || k == int(CTok.SWITCH) || k == int(CTok.FOR) || k == int(CTok.WHILE) || k == int(CTok.TYPEOF)
        || k == int(CTok.VA_ARG) || k == int(CTok.OFFSETOF))
    let after = k == int(CTok.ASM) ? " after 'asm'" : named ? " after '{word}'" : ""
    return "{c_error_where(unit, t)}: expected '('{after}"
}

// clang's error at an `__attribute__` that no `((` follows, the cursor past the keyword: `expected '(' after
// 'attribute'` or, past one `(`, `expected '(' after '('`, where clang places the missing `(`
[cold_path]
def private attribute_open_missing(var p : CParser) {
    if (kind(p) == int(CTok.LPAREN)) {
        p.pos++
        missing(p, "expected '(' after '('")
    } else {
        missing(p, "expected '(' after 'attribute'")
    }
}

//! The place and text of clang's error where a `}` is missing at token `t`: in an enum's body a name there is
//! `missing ',' between enumerators` where clang places a missing token, another token `expected '}' or ','`
//! after an enumerator's value, else `expected '= constant-expression' or end of enumerator definition`; a `;`
//! right before a `}` is `unexpected ';' before '}'`; else `expected '}'` - at the token.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_missing_rbrace(p : CParser; t : int) : string {
    let k = p.unit.toks[t].kind
    let open = brace_open_before(p, t)
    if (open >= 0 && tag_keyword_of(p, open) == int(CTok.ENUM)) {
        return "{c_missing_place(p.unit, t)}: missing ',' between enumerators" if (k == int(CTok.IDENTIFIER))
        var depth = 0
        var at = t - 1
        while (at > open && (depth > 0 || p.unit.toks[at].kind != int(CTok.COMMA))) {
            let b = p.unit.toks[at].kind
            depth += b == int(CTok.RPAREN) ? 1 : b == int(CTok.LPAREN) ? -1 : 0
            break if (depth == 0 && b == int(CTok.ASSIGN))
            at--
        }
        let valued = at > open && p.unit.toks[at].kind == int(CTok.ASSIGN)
        return "{c_error_where(p.unit, t)}: {valued ? "expected '\}' or ','" : "expected '= constant-expression' or end of enumerator definition"}"
    } elif (k == int(CTok.SEMI) && t < p.last && p.unit.toks[t + 1].kind == int(CTok.RBRACE)) {
        return "{c_where(p.unit, t)}: unexpected ';' before '\}'"
    }
    return "{c_error_where(p.unit, t)}: expected '\}'"
}

//! clang's text where a `)` is missing at token `t`: `expected ')'` at the token, or where a storage class
//! or function specifier follows a type name's specifiers, the type name's error for it
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_missing_rparen(p : CParser; t : int) : string {
    let k = p.unit.toks[t].kind
    let word = k >= int(CTok.TYPEDEF) && k <= int(CTok.THREAD_LOCAL) ? "storage class" : k >= int(CTok.INLINE) && k <= int(CTok.NORETURN) ? "function specifier" : ""
    return "expected ')'" if (empty(word) || t == 0 || !type_starts_at(p, t - 1) || p.unit.toks[t - 1].kind == int(CTok.ATTRIBUTE))
    return "type name does not allow {word} to be specified"
}

//! The place and text of clang's error where an expression is missing at token `t`: a type name right after
//! `sizeof`, `_Alignof` or `__alignof__` wants parentheses, at the end of the keyword (`c_missing_place`); a
//! typedef name is `unexpected type name`; else `expected expression` at `t`.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_missing_expression(p : CParser; t : int) : string =>
    c_expression_wanted(p, t, t > 0 ? p.unit.toks[t - 1].kind : int(CTok.EOF))

//! `c_missing_expression` from token `t` alone: `before` is the kind of the operator whose operand is missing, any
//! other kind but `sizeof`, `_Alignof` and `__alignof__` for none.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_expression_wanted(p : CParser; t, before : int) : string {
    let k = p.unit.toks[t].kind
    if ((before == int(CTok.SIZEOF) || before == int(CTok.ALIGNOF) || before == int(CTok.GNU_ALIGNOF)) && k != int(CTok.ALIGNAS) && type_starts_at(p, t)) {
        let word = before == int(CTok.SIZEOF) ? "sizeof" : before == int(CTok.ALIGNOF) ? "_Alignof" : "__alignof"
        return "{c_missing_place(p.unit, t)}: expected parentheses around type name in {word} expression"
    } elif (k == int(CTok.IDENTIFIER) && c_is_typedef(p, p.unit.toks[t].sym)) {
        return "{c_where(p.unit, t)}: unexpected type name '{c_spelling(p.unit, t)}': expected expression"
    }
    return "{c_error_where(p.unit, t)}: expected expression"
}

// clang's refusal of the token at the cursor right after the body of a tag of keyword `kw` raised (`c_tag_end_refused`):
// true when it stopped the parse there
[cold_path]
def private tag_end_failed(var p : CParser; kw : int) : bool {
    return false if (p.failed)
    let refused = c_tag_end_refused(p, p.pos, kw)
    return false if (empty(refused))
    failure(p, p.pos, refused)
    p.pos = p.last
    return true
}

//! Per token kind, whether clang asks more than the kind of the token right after a tag's body and its
//! attributes before it takes the token on (`c_tag_end_refused`): every kind but `;`, `*`, `(`, `)`, `,`, `[`,
//! `...`, `}`, an identifier and an attribute, which a declaration goes on with.
let C_TAG_END_ASKS = tag_end_asks()

def private tag_end_asks() : array<bool> {
    var asks : array<bool>
    asks |> resize(512)
    for (k in range(512)) {
        asks[k] = true
    }
    for (k in fixed_array(CTok.SEMI, CTok.STAR, CTok.LPAREN, CTok.RPAREN, CTok.COMMA, CTok.LBRACKET, CTok.ELLIPSIS, CTok.RBRACE,
                          CTok.IDENTIFIER, CTok.ATTRIBUTE)) {
        asks[int(k)] = false
    }
    return <- asks
}

//! Clang's error at token `t` right after the body of a tag of keyword `kw` and its attributes, "" where clang
//! takes `t` on (`isValidAfterTypeSpecifier`): a qualifier, a storage class but `_Thread_local` or `inline`
//! that no type specifier keyword follows; an enum's `:` in a record body, a bit-field width; the end of input,
//! where an entry's type name ends.
//! Anything else is `expected ';' after struct|union|enum` where clang places the missing `;`.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_tag_end_refused(p : CParser; t : int; kw : int) : string {
    let k = p.unit.toks[t].kind
    let qualifier = (k >= int(CTok.CONST) && k <= int(CTok.ATOMIC)) || (k >= int(CTok.TYPEDEF) && k <= int(CTok.REGISTER)) || k == int(CTok.INLINE)
    let taken = ((qualifier && !known_type_word(p.unit.toks[min(t + 1, p.last)].kind)) || k == int(CTok.EOF)
        || (k == int(CTok.COLON) && kw == int(CTok.ENUM) && in_record_body(p, t)))
    return taken ? "" : c_missing_semi(p.unit, t, "after {c_kind_name(kw)}")
}

// token kind `k` is a type specifier keyword clang knows as one without a lookup (`isKnownToBeTypeSpecifier`)
def private known_type_word(k : int) : bool {
    return ((k >= int(CTok.VOID) && k <= int(CTok.COMPLEX)) || (k >= int(CTok.STRUCT) && k <= int(CTok.ENUM)) || k == int(CTok.TYPEOF)
        || k == int(CTok.INT128))
}

// token `t` stands in a record's body: the innermost `{` open before it is a struct's or union's
def private in_record_body(p : CParser; t : int) : bool {
    let open = brace_open_before(p, t)
    return open >= 0 && tag_keyword_of(p, open) != int(CTok.ENUM) && tag_keyword_of(p, open) >= 0
}

// the innermost `{` open before token `t`, -1 for none
def private brace_open_before(p : CParser; t : int) : int {
    var depth = 0
    var at = t - 1
    while (at >= 0) {
        let k = p.unit.toks[at].kind
        if (k == int(CTok.RBRACE)) {
            depth++
        } elif (k == int(CTok.LBRACE) && depth == 0) {
            return at
        } elif (k == int(CTok.LBRACE)) {
            depth--
        }
        at--
    }
    return -1
}

// the keyword (`struct`, `union`, `enum`) of the tag whose body the `{` at token `open` opens, past its tag and
// attributes; -1 when that `{` opens no tag's body
def private tag_keyword_of(p : CParser; open : int) : int {
    var at = open - 1
    while (at >= 0) {
        let k = p.unit.toks[at].kind
        if (k == int(CTok.RPAREN)) {
            at = paren_open_before(p, at) - 1
            continue if (at >= 0 && p.unit.toks[at].kind == int(CTok.ATTRIBUTE))
            return -1
        }
        return k if (k >= int(CTok.STRUCT) && k <= int(CTok.ENUM))
        return -1 if (k != int(CTok.IDENTIFIER) && k != int(CTok.ATTRIBUTE))
        at--
    }
    return -1
}

// the `(` that the `)` at token `close` closes, -1 for none
def private paren_open_before(p : CParser; close : int) : int {
    var depth = 0
    var at = close
    while (at >= 0) {
        let k = p.unit.toks[at].kind
        depth += k == int(CTok.RPAREN) ? 1 : k == int(CTok.LPAREN) ? -1 : 0
        return at if (depth == 0)
        at--
    }
    return -1
}

//! Clang's error where the identifier at token `at` - a declarator's name a word or a `*` follows - stands among a
//! declaration's specifiers right after a tag's definition: `expected ';' after struct|union|enum` at the end of
//! the definition's `}` (`DiagnoseMissingSemiAfterTagDefinition`); "" otherwise.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_tag_definition_unended(p : CParser; at : int) : string {
    return "" if (at <= 0 || at >= p.last || p.unit.toks[at].kind != int(CTok.IDENTIFIER))
    let next = p.unit.toks[at + 1].kind
    return "" if (next != int(CTok.IDENTIFIER) && next != int(CTok.STAR))
    return tag_definition_before(p, at, true)
}

//! Clang's error at the end of input `t` where a declaration's declarator is due right after a tag's definition among
//! its specifiers, attributes alone after it: `expected ';' after struct|union|enum` where a token missing before
//! `t` is placed; "" otherwise.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_tag_definition_at_end(p : CParser; t : int) : string {
    return "" if (t != p.last || t <= 0 || p.unit.toks[t].kind != int(CTok.EOF))
    return tag_definition_before(p, t, false)
}

// clang's `expected ';' after struct|union|enum` for the tag definition that ends the specifiers before token `at` -
// past the attributes after it, and the qualifiers and function specifiers when `words` - at the end of its `}` when
// `words`, else where a token missing before `at` is placed; "" otherwise
def private tag_definition_before(p : CParser; at : int; words : bool) : string {
    var t = at - 1
    while (t >= 0) {
        let k = p.unit.toks[t].kind
        if (k == int(CTok.RPAREN)) {
            let open = paren_open_before(p, t)
            break if (open < 1 || (p.unit.toks[open - 1].kind != int(CTok.ATTRIBUTE) && p.unit.toks[open - 1].kind != int(CTok.ALIGNAS)))
            t = open - 2
        } elif ((words && k >= int(CTok.CONST) && k <= int(CTok.NORETURN)) || k == int(CTok.ATTRIBUTE)) {
            t--
        } else {
            break
        }
    }
    return "" if (t < 0 || p.unit.toks[t].kind != int(CTok.RBRACE))
    let open = brace_open_before(p, t)
    let kw = open >= 0 ? tag_keyword_of(p, open) : -1
    return kw >= 0 ? "{c_missing_place(p.unit, words ? t + 1 : at)}: expected ';' after {c_kind_name(kw)}" : ""
}

// the constructs whose `;` clang takes with `ExpectAndConsumeSemi`, which reads a stray `)` or `]` before it
let SEMI_WORDS_CHECKED = fixed_array("after expression", "after top level declarator", "at end of declaration", "after '_Static_assert'")

//! the first error, `what`, where clang places a token missing before the cursor (`c_missing_place`)
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags")]
def private missing(var p : CParser; what : string) {
    if (!p.failed) {
        failure(p, p.pos, "{c_missing_place(p.unit, p.pos)}: {what}")
    }
    p.pos = p.last
}

//! a construct the parser does not take
def private refuse(var p : CParser; construct : string) {
    if (!p.failed && !empty(p.refusal)) {
        failure(p, p.pos, p.refusal)
        p.pos = p.last
        return
    }
    stop(p, "{construct} is not parsed")
}

//! the construct at token `at`, read whole, refused once the unit is read, as Dumper A refuses it:
//! an error clang's parser raises later in the unit comes first, and so does an earlier refusal
def private refuse_later(var p : CParser; at : int; construct : string) {
    if (empty(p.refusal)) {
        p.refusal = "{c_where(p.unit, at)}: {construct} is not parsed"
    }
}

// at the unit's end the read's error, then the refusal `refuse_later` held
def private raise_refusal(var p : CParser) {
    if (!p.failed && p.held_at >= 0) {
        failure(p, p.pos, p.unit.err)
    } elif (!p.failed && !empty(p.refusal)) {
        failure(p, p.pos, p.refusal)
    }
}

//! a prefix's end met where the punctuator `k` closes a construct (`c_parse_prefix`): the construct
//! closed there, as the tokens the parser took stop inside it
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-first-error")]
def private closes_at_end(p : CParser; k : CTok) : bool {
    return (p.prefix && kind(p) == int(CTok.EOF)
        && (k == CTok.SEMI || k == CTok.RPAREN || k == CTok.RBRACKET || k == CTok.RBRACE))
}

//! the punctuator `k` that closes construct `n`, made from the tokens before the cursor, taken;
//! `n` is marked open when a prefix's end closes it - not past an error in it, which closes nothing -
//! `n` returned ending at the cursor's token before
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-first-error")]
def private closing(var p : CParser; k : CTok; n : int) : int {
    if (closes_at_end(p, k)) {
        if (!p.failed) {
            p.open_nodes[n] = true
        }
    } else {
        take(p, k)
    }
    if (c_node_has_last(p.ast.nodes[n].kind)) {
        p.ast.nodes[n].last = p.pos - 1
    }
    return n
}

def private accept(var p : CParser; k : CTok) : bool {
    return false if (p.unit.toks[p.pos].kind != int(k))
    p.pos++
    return true
}

//! the punctuator `k` at the cursor taken; `clang` is clang's text at a bad byte where it is not
//! `expected '<k>'`, or the words of the construct a `;` ends (`take_ending`); a `;` right before the `)`, `]` or `}`
//! it wants is clang's error at the `;`
def private take(var p : CParser; k : CTok; clang : string = "") {
    return if (closes_at_end(p, k))
    if (!accept(p, k)) {
        if (kind(p) == int(CTok.SEMI) && (k == CTok.RPAREN || k == CTok.RBRACKET || k == CTok.RBRACE) && kind_at(p, 1) == int(k)) {
            stop(p, "unexpected ';' before '{c_kind_name(int(k))}'")
        } else {
            take_failed(p, k, clang)
        }
    }
}

//! the punctuator `k` refused at the cursor: a `for` header's `;` is clang's `clang` at the token, a `;`
//! that ends the construct `clang` names (`take_ending`'s words) clang's error for it (`c_semi_missed`),
//! a label's `:` clang's (`c_missing_label_colon`), a `}` clang's (`c_missing_rbrace`), a conditional's `:` and a `do`'s `while` clang's at the token, a `(` clang's (`c_missing_lparen`), a `)` clang's (`c_missing_rparen`), a `]` clang's
//! `expected ']'` at the token, a `,` whose `clang` is `expected ','` that text where clang places a missing
//! token, one whose `clang` is `expected ')'` clang's missing `)`; else `fail`
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def private take_failed(var p : CParser; k : CTok; clang : string) {
    if (k == CTok.SEMI && clang == FOR_SEMI) {
        stop(p, clang)
    } elif (k == CTok.SEMI && !empty(clang)) {
        if (!p.failed) {
            failure(p, p.pos, c_semi_missed(p, p.pos, clang))
        }
        p.pos = p.last
    } elif (k == CTok.COLON && !empty(clang)) {
        if (!p.failed) {
            failure(p, p.pos, c_missing_label_colon(p.unit, p.pos, clang))
        }
        p.pos = p.last
    } elif (k == CTok.RPAREN) {
        stop(p, c_missing_rparen(p, p.pos))
    } elif (k == CTok.RBRACKET) {
        stop(p, "expected ']'")
    } elif (k == CTok.LPAREN) {
        if (!p.failed) {
            failure(p, p.pos, c_missing_lparen(p, p.pos, clang))
        }
        p.pos = p.last
    } elif (k == CTok.RBRACE) {
        if (!p.failed) {
            failure(p, p.pos, c_missing_rbrace(p, p.pos))
        }
        p.pos = p.last
    } elif (k == CTok.WHILE) {
        stop(p, "expected 'while' in do/while loop")
    } elif (k == CTok.COLON && empty(clang)) {
        stop(p, "expected ':'")
    } elif (k == CTok.COMMA && clang == "expected ','") {
        missing(p, clang)
    } elif (k == CTok.COMMA && clang == "expected ')'") {
        stop(p, c_missing_rparen(p, p.pos))
    } else {
        fail(p, "'{c_kind_name(int(k))}'", clang)
    }
}

//! the punctuator `k` at the cursor taken where clang reads a `;` right before it as any other token: an asm
//! statement's `)`, `__builtin_va_arg`'s, a record or enum body's `}`
def private take_plain(var p : CParser; k : CTok) {
    return if (closes_at_end(p, k))
    if (!accept(p, k)) {
        take_failed(p, k, "")
    }
}

//! one level deeper, or false and a refusal past `C_MAX_DEPTH`
[arch(at="ARCHITECTURE_PARSER.md#c-parser-errors")]
def private enter(var p : CParser) : bool {
    p.depth++
    return true if (p.depth <= C_MAX_DEPTH)
    refuse(p, "nesting deeper than {C_MAX_DEPTH} levels")
    return false
}

def private leave(var p : CParser) {
    p.depth--
}

//! a new node of `kind` from token `tok` to the token before the cursor, its `last` unless the
//! caller sets it: a leaf expression 1 deep, any other kind but an expression with operands 0;
//! an expression with operands is `expr_node`'s, so this one stays small enough to splice
[arch(at="ARCHITECTURE_PARSER.md#c-expression-depth")]
def private node(var p : CParser; kind : CNode; tok : int; op : int = 0; a : int = -1; b : int = -1; c : int = -1) : int {
    p.ast.nodes |> push(unsafe(CNodeRec(uninitialized kind = kind, op = op, a = a, b = b, c = c, d = -1, next = -1, tok = tok, last = c_node_has_last(kind) ? p.pos - 1 : -1, depth = int(kind) <= int(CNode.FUNC_NAME) ? 1 : 0)))
    return length(p.ast.nodes) - 1
}

//! `node` for a kind with operands: its depth is counted and bounded (a frequent kind's is `quick_node`'s)
[arch(at="ARCHITECTURE_PARSER.md#c-expression-depth")]
def private expr_node(var p : CParser; kind : CNode; tok, op, a : int; b : int = -1; c : int = -1) : int {
    let depth = c_expr_depth(p.ast, kind, a, b, c)
    if (depth > C_MAX_EXPR_DEPTH) {
        c_expr_too_deep(p, kind, tok, c)
    }
    p.ast.nodes |> push(unsafe(CNodeRec(uninitialized kind = kind, op = op, a = a, b = b, c = c, d = -1, next = -1, tok = tok, last = c_node_has_last(kind) ? p.pos - 1 : -1, depth = depth)))
    return length(p.ast.nodes) - 1
}

//! `expr_node` for a frequent kind whose operand nodes are `a` and, with `two`, `b`: one more than
//! the deeper one's depth, read with no `EXPR_FIELDS` lookup
[arch(at="ARCHITECTURE_PARSER.md#c-expression-depth")]
def private quick_node(var p : CParser; kind : CNode; tok, op, a, b, c : int; two : bool) : int {
    let depth = max(a >= 0 ? p.ast.nodes[a].depth : 0, two && b >= 0 ? p.ast.nodes[b].depth : 0) + 1
    if (depth > C_MAX_EXPR_DEPTH) {
        c_expr_too_deep(p, kind, tok, c)
    }
    p.ast.nodes |> push(unsafe(CNodeRec(uninitialized kind = kind, op = op, a = a, b = b, c = c, d = -1, next = -1, tok = tok, last = c_node_has_last(kind) ? p.pos - 1 : -1, depth = depth)))
    return length(p.ast.nodes) - 1
}

//! The `CNodeRec.depth` of a node of `kind` with fields `a`, `b`, `c`: for an expression, one more
//! than its deepest operand's, a list's deepest item counted; 0 for any other node, so a statement,
//! a type name or an initializer list starts the count again.
[inline, arch(at="ARCHITECTURE_PARSER.md#c-expression-depth")]
def c_expr_depth(ast : CAst; kind : CNode; a, b, c : int) : int {
    let fields = EXPR_FIELDS[int(kind)]
    var depth = 0
    if ((fields & (1 << 1)) != 0 && a >= 0) {
        depth = ast.nodes[a].depth
    }
    if ((fields & (1 << 2)) != 0 && b >= 0) {
        depth = max(depth, ast.nodes[b].depth)
    }
    if ((fields & (1 << 3)) != 0 && c >= 0) {
        depth = max(depth, ast.nodes[c].depth)
    }
    var item = (fields & EXPR_LIST) != 0 ? b : -1
    while (item >= 0) {
        depth = max(depth, ast.nodes[item].depth)
        item = ast.nodes[item].next
    }
    return depth + (fields & 1)
}

//! The refusal of a node of `kind` past `C_MAX_EXPR_DEPTH`, unless an error came first: at the node's
//! operator token (`c` of a binary, assignment, postfix or member node), else at `tok`, or the
//! refusal held before it; the cursor moves to the end, so a node's maker takes its own tokens
//! before it makes the node.
[arch(at="ARCHITECTURE_PARSER.md#c-expression-depth")]
def c_expr_too_deep(var p : CParser; kind : CNode; tok, c : int) {
    return if (p.failed)
    let at = kind == CNode.BINARY || kind == CNode.ASSIGN || kind == CNode.POSTFIX || kind == CNode.MEMBER ? c : tok
    let held = p.held_at >= 0 && at >= p.held_at
    p.failed = true
    p.failed_at = held ? -1 : at
    p.err = (held ? p.unit.err
        : !empty(p.refusal) ? p.refusal
        : "{c_error_where(p.unit, at)}: an expression deeper than {C_MAX_EXPR_DEPTH} levels is not converted (a converter limit: clang accepts it)")
    p.cut = int2(empty(p.items) ? p.decl_start : p.items[length(p.items) - 1], at)
    p.pos = p.last
}

//! the token node `n` ends at, or the one before the cursor for no node
def private end_of(p : CParser; n : int) : int => n >= 0 ? p.ast.nodes[n].last : p.pos - 1

//! The last token of statement `s` as clang's statement range ends it: its `last`, or for a
//! declaration, which carries none, the `;` that ends it; -1 for no statement.
def c_statement_end(p : CParser; s : int) : int {
    return -1 if (s < 0)
    return p.ast.nodes[s].last if (p.ast.nodes[s].last >= 0)
    var depth = 0
    var at = p.ast.nodes[s].tok
    while (at < length(p.unit.toks)) {
        let k = p.unit.toks[at].kind
        if (k == int(CTok.LPAREN) || k == int(CTok.LBRACKET) || k == int(CTok.LBRACE)) {
            depth++
        } elif (k == int(CTok.RPAREN) || k == int(CTok.RBRACKET) || k == int(CTok.RBRACE)) {
            depth--
        } elif (k == int(CTok.SEMI) && depth == 0) {
            return at
        } elif (k == int(CTok.EOF)) {
            break
        }
        at++
    }
    return -1
}

//! Labels `first` to `last`, each the statement of the one before, ended where clang ends them:
//! with `last`'s statement `s`, or, when `last` has none, at `last`'s `:`.
def c_labels_end(var p : CParser; first, last, s : int) {
    let end = s >= 0 ? c_statement_end(p, s) : p.ast.nodes[last].last
    return if (end < 0)
    var n = first
    while (n >= 0) {
        p.ast.nodes[n].last = end
        break if (n == last)
        let kind = p.ast.nodes[n].kind
        n = kind == CNode.LABEL ? p.ast.nodes[n].b : kind == CNode.CASE ? p.ast.nodes[n].c : p.ast.nodes[n].a
    }
}

//! the token node `n` starts at, or the cursor's for no node
def private start_of(p : CParser; n : int) : int => n >= 0 ? p.ast.nodes[n].tok : p.pos

//! the construct a keyword names that the parser refuses wherever it stands, "" for any other kind
def private refused_word(k : int) : string {
    if (k == int(CTok.GENERIC)) {
        return "a generic selection (_Generic)"
    } elif (k == int(CTok.IMAGINARY)) {
        return "the _Imaginary type"
    } elif (k == int(CTok.INT128)) {
        return "the __int128 type"
    } elif (k == int(CTok.AUTO_TYPE)) {
        return "__auto_type"
    } elif (k == int(CTok.LOCAL_LABEL)) {
        return "a local label declaration (__label__)"
    } elif (k == int(CTok.REAL_PART)) {
        return "__real__"
    } elif (k == int(CTok.IMAG_PART)) {
        return "__imag__"
    }
    return ""
}

def private is_type_keyword(k : int) : bool => k >= int(CTok.VOID) && k <= int(CTok.COMPLEX)

def private is_qualifier(k : int) : bool => k >= int(CTok.CONST) && k <= int(CTok.ATOMIC)

//! token `t` starts a type name: a specifier or qualifier keyword, a tag, `typeof`, an attribute, a
//! refused type word (so it is refused by name), or an identifier the table binds as a typedef
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def private type_starts_at(p : CParser; t : int) : bool {
    let tok = p.unit.toks[min(t, p.last)]
    let k = tok.kind
    return (is_type_keyword(k) || is_qualifier(k) || (k >= int(CTok.STRUCT) && k <= int(CTok.ENUM))
        || k == int(CTok.TYPEOF) || k == int(CTok.ATTRIBUTE) || k == int(CTok.ALIGNAS)
        || k == int(CTok.INT128) || k == int(CTok.AUTO_TYPE) || k == int(CTok.IMAGINARY)
        || (k == int(CTok.IDENTIFIER) && c_is_typedef(p, tok.sym)))
}

//! `__attribute__((...))` at the cursor, kept whole: its node spans its tokens to the `)` that
//! balances the first `(`
def private attribute(var p : CParser) : int {
    let at = p.pos
    p.pos++
    if (kind(p) == int(CTok.UNKNOWN)) {
        missing(p, "expected '(' after 'attribute'")
        return -1
    } elif (kind(p) == int(CTok.LPAREN) && kind_at(p, 1) == int(CTok.UNKNOWN)) {
        p.pos++
        missing(p, "expected '(' after '('")
        return -1
    } elif (kind(p) != int(CTok.LPAREN) || kind_at(p, 1) != int(CTok.LPAREN)) {
        attribute_open_missing(p)
        return -1
    }
    let first = p.pos
    let last = closes_before_end(p, first) ? balanced(p, CTok.LPAREN, CTok.RPAREN, "')' closing __attribute__") : -1
    if (last < 0 && !p.failed) {
        p.pos = first + 2
        attribute_list(p)
        return -1
    }
    return -1 if (last < 0)
    for (t in range(first, last)) {
        if (p.unit.toks[t].kind == int(CTok.UNKNOWN)) {
            p.pos = first + 2
            attribute_list(p)
            return -1
        }
    }
    return -1 if (!attribute_values_read(p, first + 2, last - 1))
    return node(p, CNode.ATTRIBUTE, at, 0, at, last)
}

//! Whether token `t` is spelled `word`, read in place.
def c_spells(unit : CUnit; t : int; word : string) : bool {
    let span = c_span(unit, t)
    return false if (span.len != length(word))
    var same = true
    peek_data(word) $(chars) {
        for (i in range(span.len)) {
            same = same && unsafe(span.data[i]) == chars[i]
        }
    }
    return same
}

//! the argument of each `aligned` and `vector_size` in the attribute list of tokens `first` to `last`, read as an
//! assignment expression into `p.attribute_values`, as clang's parser reads it; false with the error set
def private attribute_values_read(var p : CParser; first, last : int) : bool {
    let resume = p.pos
    var depth = 0
    for (t in range(first, last)) {
        let k = p.unit.toks[t].kind
        if (depth == 0 && (c_spells(p.unit, t, "aligned") || c_spells(p.unit, t, "__aligned__") || c_spells(p.unit, t, "vector_size") || c_spells(p.unit, t, "__vector_size__")) && t + 2 < last && p.unit.toks[t + 1].kind == int(CTok.LPAREN) && p.unit.toks[t + 2].kind != int(CTok.RPAREN)) {
            p.pos = t + 2
            let n = c_assignment(p)
            return false if (p.failed)
            p.attribute_values[t + 2] = n
        }
        depth += k == int(CTok.LPAREN) ? 1 : k == int(CTok.RPAREN) ? -1 : 0
    }
    p.pos = resume
    return true
}

//! clang's GNU attribute arguments that must be string literals, a bit per argument: clang 22's
//! generated `CLANG_ATTR_STRING_LITERAL_ARG_LIST` for the GNU spelling
let ATTR_STRING_ARGS <- {
    "__arm_agnostic" => 4294967295u, "__arm_in" => 4294967295u, "__arm_inout" => 4294967295u, "__arm_new" => 4294967295u,
    "__arm_out" => 4294967295u, "__arm_preserves" => 4294967295u, "abi_tag" => 4294967295u, "acquire_handle" => 1u,
    "alias" => 1u, "allocate" => 1u, "annotate" => 1u, "annotate_type" => 1u, "blocks" => 1u, "btf_decl_tag" => 1u,
    "btf_type_tag" => 1u, "callable_when" => 4294967295u, "capability" => 1u, "cfi_salt" => 1u, "code_seg" => 1u,
    "deprecated" => 3u, "diagnose_if" => 14u, "enable_if" => 2u, "enforce_tcb" => 1u, "enforce_tcb_leaf" => 1u,
    "error" => 1u, "export_name" => 1u, "external_source_symbol" => 11u, "function_return" => 1u, "ifunc" => 1u,
    "import_module" => 1u, "import_name" => 1u, "init_seg" => 1u, "interrupt_save_fp" => 1u, "model" => 1u,
    "modular_format" => 4294967294u, "no_builtin" => 4294967295u, "no_sanitize" => 4294967295u,
    "no_specializations" => 1u, "nodiscard" => 1u, "objc_runtime_name" => 1u, "patchable_function_entry" => 4u,
    "pcs" => 1u, "ptrauth_vtable_pointer" => 7u, "register" => 3u, "release_handle" => 1u, "resource_class" => 1u,
    "section" => 1u, "shader" => 1u, "shared_capability" => 1u, "suppress" => 4294967295u, "swift_async_name" => 1u,
    "swift_attr" => 1u, "swift_bridge" => 1u, "swift_name" => 1u, "target" => 1u, "target_clones" => 4294967295u,
    "target_version" => 1u, "tls_model" => 1u, "type_visibility" => 1u, "unavailable" => 1u, "use_handle" => 1u,
    "uuid" => 1u, "visibility" => 1u, "warn_unused_result" => 1u, "warning" => 1u, "weakref" => 1u,
    "zero_call_used_regs" => 1u
}

//! clang 22's generated `CLANG_ATTR_TYPE_ARG_LIST`: the attributes whose argument is a type name
let private ATTR_TYPE_ARGS <- {
    "Owner", "Pointer", "contained_type", "iboutletcollection", "preferred_name", "preferred_type",
    "sycl_kernel_entry_point", "vec_type_hint"
}

//! the attribute list of an `__attribute__((...))` that holds a bad byte or is not closed before
//! the end of input, the cursor past its `((`, read as clang's parser reads it, to clang's first
//! error: names (identifiers or keywords) with optional arguments, separated by commas, then `))`
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-attribute-bad-byte")]
def private attribute_list(var p : CParser) {
    while (!p.failed) {
        if (accept(p, CTok.COMMA)) {
            continue
        }
        break if (p.unit.toks[p.pos].sym < 0)
        var name = c_spelling(p.unit, p.pos)
        if (length(name) > 4 && starts_with(name, "__") && ends_with(name, "__")) {
            name = slice(name, 2, length(name) - 2)
        }
        let written = c_spelling(p.unit, p.pos)
        p.pos++
        if (accept(p, CTok.LPAREN)) {
            attribute_arguments(p, name, written)
        }
        break if (kind(p) != int(CTok.COMMA))
    }
    for (_ in range(2)) {
        if (!p.failed && !accept(p, CTok.RPAREN)) {
            missing(p, "expected ')'")
        }
    }
    if (!p.failed) {
        stop(p, "expected ')'")
    }
}

//! the arguments of attribute `name` (`written` as spelled), the cursor past their `(`: a string
//! literal where clang's table wants one, a type name for a type-argument attribute, `availability`'s
//! own clauses, an assignment expression elsewhere
def private attribute_arguments(var p : CParser; name, written : string) {
    if (key_exists(ATTR_TYPE_ARGS, name)) {
        c_type_name(p)
        if (!p.failed && kind(p) == int(CTok.UNKNOWN)) {
            stop(p, "expected ')'")
        }
    } else {
        let strings = ATTR_STRING_ARGS?[name] ?? 0u
        var arg = 0u
        while (!p.failed && !(arg == 0u && kind(p) == int(CTok.RPAREN))) {
            let as_string = arg < 32u && (strings & (1u << arg)) != 0u
            if (name == "availability") {
                availability_argument(p, arg)
            } elif (as_string && kind(p) == int(CTok.STRING_LITERAL)) {
                string_literal(p)
            } elif (as_string) {
                stop(p, "expected string literal as argument of '{written}' attribute")
            } else {
                c_assignment(p)
            }
            break if (p.failed || !accept(p, CTok.COMMA))
            arg++
        }
    }
    if (!p.failed && !accept(p, CTok.RPAREN)) {
        missing(p, "expected ')'")
    }
}

//! one clause of `availability(platform, introduced=V, ...)`: the platform name first, then a
//! clause's keyword and its version or message, with clang's texts at a bad byte: after the
//! platform a missing `,` at the end of the token before, after any other clause `expected ')'`
def private availability_argument(var p : CParser; arg : uint) {
    if (arg == 0u && kind(p) != int(CTok.IDENTIFIER)) {
        stop(p, "expected a platform name, e.g., 'macos'")
        return
    } elif (arg == 0u) {
        p.pos++
    } elif (kind(p) != int(CTok.IDENTIFIER)) {
        stop(p, "expected 'introduced', 'deprecated', or 'obsoleted'")
        return
    } else {
        let keyword = c_spelling(p.unit, p.pos)
        p.pos++
        let message = keyword == "message" || keyword == "replacement"
        if (accept(p, CTok.ASSIGN) && kind(p) == int(CTok.UNKNOWN)) {
            stop(p, message ? "expected string literal for optional message in 'availability' attribute"
                : "expected a version of the form 'major[.minor[.subminor]]'")
            return
        } elif (p.unit.toks[p.pos - 1].kind == int(CTok.ASSIGN)) {
            c_assignment(p)
        }
    }
    if (!p.failed && kind(p) == int(CTok.UNKNOWN) && arg == 0u) {
        missing(p, "expected ','")
    } elif (!p.failed && kind(p) == int(CTok.UNKNOWN)) {
        stop(p, "expected ')'")
    }
}

//! whether the `(` at token `first` is balanced before the end of input
def private closes_before_end(p : CParser; first : int) : bool {
    var depth = 0
    for (t in range(first, length(p.unit.toks))) {
        let k = p.unit.toks[t].kind
        return false if (k == int(CTok.EOF))
        depth += k == int(CTok.LPAREN) ? 1 : k == int(CTok.RPAREN) ? -1 : 0
        return true if (depth == 0)
    }
    return false
}

//! the token that closes the `open` at the cursor, counting `open` and `close`, the cursor past
//! it; -1 and `expected <closing>` at the end of input
def private balanced(var p : CParser; open, close : CTok; closing : string) : int {
    var depth = 0
    while (!p.failed) {
        let k = kind(p)
        if (k == int(CTok.EOF)) {
            fail(p, closing)
            return -1
        }
        depth += k == int(open) ? 1 : k == int(close) ? -1 : 0
        p.pos++
        return p.pos - 1 if (depth == 0)
    }
    return -1
}

def private attributes(var p : CParser) : int {
    var list = CList()
    while (!p.failed && kind(p) == int(CTok.ATTRIBUTE)) {
        c_append(p.ast, list, attribute(p))
    }
    return list.head
}

//! an enum's enumerators to its `}`, the cursor past its `{`: each name an ordinary identifier from
//! the end of its enumerator on, so it shadows a typedef name; a trailing comma stays
[arch(at="ARCHITECTURE_RECORDS.md#c-records")]
def private enumerators(var p : CParser) : int {
    var list = CList()
    while (!p.failed) {
        if (kind(p) != int(CTok.IDENTIFIER)) {
            fail(p, "an enumerator", "expected identifier")
            break
        }
        let at = p.pos
        let name = sym(p)
        p.pos++
        let attrs = attributes(p)
        let value = accept(p, CTok.ASSIGN) ? c_constant_expression(p) : -1
        if (!p.failed && kind(p) == int(CTok.UNKNOWN)) {
            stop(p, value < 0 ? "expected '= constant-expression' or end of enumerator definition" : "expected '\}' or ','")
            break
        }
        let redefined = enumerator_checked(p, name, !p.failed)
        if (redefined) {
            failure(p, at, "{c_where(p.unit, at)}: {c_redefinition(p, name, CBinding.ORDINARY, true)}")
            p.pos = p.last
            break
        }
        c_append(p.ast, list, node(p, CNode.ENUMERATOR, at, 0, name, value, attrs))
        break if (!accept(p, CTok.COMMA) || kind(p) == int(CTok.RBRACE))
    }
    return list.head
}

//! a record's member declarations to its `}`, the cursor past its `{`: `__extension__`s,
//! specifiers, then member declarators, each a declarator, a bit-field width or both, with the
//! attributes before and after it; none for an anonymous member. A `;` alone and `_Static_assert`
//! stand among them; a member name binds nothing in the ordinary scope
[arch(at="ARCHITECTURE_RECORDS.md#c-records")]
def private member_declarations(var p : CParser) : int {
    var list = CList()
    while (!p.failed && kind(p) != int(CTok.RBRACE) && !closes_at_end(p, CTok.RBRACE)) {
        if (pass_pragmas(p, CFpPlace.none, true, false)) {
            continue
        } elif (annot(p) == CAnnot.fp || annot(p) == CAnnot.ms_struct || annot(p) == CAnnot.loop) {
            stop(p, "this pragma cannot appear in struct declaration")
            break
        } elif (accept(p, CTok.SEMI)) {
            continue
        } elif (kind(p) == int(CTok.STATIC_ASSERT)) {
            c_append(p.ast, list, static_assert_decl(p))
            continue
        }
        let at = p.pos
        var extension = 0
        while (accept(p, CTok.EXTENSION)) {
            extension = 1
        }
        var typed = false
        let specs = specifiers(p, CSpecifiers.TYPE_NAME, typed)
        if (specs < 0) {
            if (kind(p) == int(CTok.EOF)) {
                stop(p, "expected '\}'")
            } else {
                fail(p, "a member declaration", "type name requires a specifier or qualifier")
            }
            break
        } elif (!typed && kind(p) == int(CTok.UNKNOWN)) {
            stop(p, "expected member name or ';' after declaration specifiers")
            break
        } elif (!typed && kind(p) == int(CTok.IDENTIFIER) && !continues_member(kind_at(p, 1))) {
            stop(p, "unknown type name '{c_spelling(p.unit, p.pos)}'")
            break
        }
        var members = CList()
        var first = true
        var more = kind(p) != int(CTok.SEMI) && !closes_at_end(p, CTok.SEMI)
        while (!p.failed && more) {
            var attrs = CList()
            c_append(p.ast, attrs, first ? -1 : attributes(p))
            let member_at = p.pos
            if (kind(p) == int(CTok.UNKNOWN)) {
                stop(p, "expected member name or ';' after declaration specifiers")
                break
            }
            let d = kind(p) == int(CTok.COLON) ? -1 : declarator(p, CDeclarator.MEMBER)
            array_context(p, d, false)
            break if (identifier_list_refused(p, d))
            let width = accept(p, CTok.COLON) ? c_constant_expression(p) : -1
            c_append(p.ast, attrs, attributes(p))
            break if (!typed && untyped_member(p, d, member_at))
            c_append(p.ast, members, node(p, CNode.MEMBER_DECLARATOR, member_at, 0, d, width, attrs.head))
            first = false
            more = accept(p, CTok.COMMA) && !closes_at_end(p, CTok.SEMI)
        }
        // the last member's `;` missing before the `}`, which clang takes with a warning
        if (members.head < 0 || kind(p) != int(CTok.RBRACE)) {
            take_semi(p, "at end of declaration list")
        }
        c_append(p.ast, list, node(p, CNode.MEMBER_DECL, at, extension, specs, members.head))
    }
    return list.head
}

//! `struct`, `union` or `enum`, attributes, a tag, then a body in braces and the attributes after
//! it: a tag or a body at least. A tag binds nothing in the ordinary scope; a body opens a level
[arch(at="ARCHITECTURE_RECORDS.md#c-records")]
def private tag_specifier(var p : CParser) : int {
    let at = p.pos
    let k = kind(p)
    p.pos++
    var attrs = CList()
    c_append(p.ast, attrs, attributes(p))
    var tag = -1
    if (kind(p) == int(CTok.IDENTIFIER)) {
        tag = sym(p)
        p.pos++
    }
    var has_body = 0
    var body = -1
    if (kind(p) == int(CTok.LBRACE)) {
        return -1 if (!enter(p))
        p.pos++
        body = k == int(CTok.ENUM) ? enumerators(p) : member_declarations(p)
        take_plain(p, CTok.RBRACE)
        leave(p)
        has_body = 1
        c_append(p.ast, attrs, attributes(p))
        if (C_TAG_END_ASKS[kind(p)]) {
            return -1 if (tag_end_failed(p, k))
        }
    } elif (tag < 0 && k != int(CTok.ENUM)) {
        p.pos = at
        stop(p, "declaration of anonymous {c_kind_name(k)} must be a definition")
        return -1
    } elif (tag < 0) {
        fail(p, "a tag name or '\{' after '{c_kind_name(k)}'", "expected identifier or '\{'")
        return -1
    }
    let is_enum = k == int(CTok.ENUM)
    let n = node(p, is_enum ? CNode.SPEC_ENUM : CNode.SPEC_RECORD, at, is_enum ? 0 : k, tag, has_body, body)
    p.ast.nodes[n].d = attrs.head
    return n
}

//! `_Atomic ( type-name )`, the atomic type specifier (C11 6.7.2.4)
def private atomic_specifier(var p : CParser) : int {
    let at = p.pos
    p.pos++
    take(p, CTok.LPAREN)
    let n = node(p, CNode.SPEC_ATOMIC_TYPE, at, 0, c_type_name(p, true))
    take(p, CTok.RPAREN)
    return n
}

//! `typeof (...)` or `_Alignas (...)`: a type name when one starts after the `(`, else an expression
def private typeof_or_alignas(var p : CParser) : int {
    let at = p.pos
    let is_typeof = kind(p) == int(CTok.TYPEOF)
    p.pos++
    take(p, CTok.LPAREN)
    var n = -1
    if (p.unit.toks[p.pos].kind != int(CTok.ALIGNAS) && type_starts_at(p, p.pos)) {
        let t = c_type_name(p, true)
        n = node(p, is_typeof ? CNode.SPEC_TYPEOF_TYPE : CNode.SPEC_ALIGNAS_TYPE, at, 0, t)
    } else {
        let e = is_typeof ? c_expression(p) : c_constant_expression(p)
        n = node(p, is_typeof ? CNode.SPEC_TYPEOF_EXPR : CNode.SPEC_ALIGNAS_EXPR, at, 0, e)
    }
    take(p, CTok.RPAREN)
    return n
}

//! A type specifier of C11 6.7.2 as one bit of a set: a builtin keyword's bit by its kind's place
//! after `void`, a second `long` its own bit, and a typedef name, a tag or `typeof` one bit for all.
let private SPEC_LONG = 1 << (int(CTok.LONG) - int(CTok.VOID))

let private SPEC_LONG_LONG = 1 << 12

let private SPEC_OTHER = 1 << 13

//! The largest sets of type specifiers that combine (C11 6.7.2p2; `_Complex` beside every integer
//! type and alone, as GNU C takes it); a set combines when one of these holds it.
let private SPEC_SETS = fixed_array(
    spec_set(fixed_array(CTok.VOID)),
    spec_set(fixed_array(CTok.CHAR, CTok.SIGNED, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.CHAR, CTok.UNSIGNED, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.SHORT, CTok.INT, CTok.SIGNED, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.SHORT, CTok.INT, CTok.UNSIGNED, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.LONG, CTok.INT, CTok.SIGNED, CTok.COMPLEX)) | SPEC_LONG_LONG,
    spec_set(fixed_array(CTok.LONG, CTok.INT, CTok.UNSIGNED, CTok.COMPLEX)) | SPEC_LONG_LONG,
    spec_set(fixed_array(CTok.FLOAT, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.LONG, CTok.DOUBLE, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.BOOL)),
    SPEC_OTHER)

def private spec_set(kinds : CTok[]) : int {
    var set = 0
    for (k in kinds) {
        set |= 1 << (int(k) - int(CTok.VOID))
    }
    return set
}

//! the set `set` of type specifiers with the one of kind `k` added (`IDENTIFIER` for a typedef name,
//! a tag or `typeof`), or -1 when the result is in no set of `SPEC_SETS`
[arch(at="ARCHITECTURE_PARSER.md#c-type-names")]
def private with_specifier(set, k : int) : int {
    var bit = is_type_keyword(k) ? 1 << (k - int(CTok.VOID)) : SPEC_OTHER
    if (bit == SPEC_LONG && (set & SPEC_LONG) != 0) {
        bit = SPEC_LONG_LONG
    }
    return -1 if ((set & bit) != 0)
    let joined = set | bit
    for (valid in SPEC_SETS) {
        return joined if ((joined & ~valid) == 0)
    }
    return -1
}

//! Where a list of specifiers stands, which decides the storage classes and function specifiers it
//! takes: none in a type name, `register` alone in a parameter, any in a declaration.
enum CSpecifiers {
    TYPE_NAME
    PARAMETER
    OLD_STYLE   //!< an old-style declaration list's: a storage class other than `register` kept, refused in clang's order (`old_style_word`)
    DECLARATION
}

// the set `storage` of an old-style declaration's storage classes with its specifier word at the cursor added,
// the word kept in `CParser.param_word` as a parameter's is (`c_parameter_word_with`); -1 with the error raised
// when it does not combine with them, or when it is a `_Noreturn` that is the list's first token (`first`: no
// specifier before it in the declaration, a `)` right before it), which clang refuses once the attributes right
// after it are read
[arch(at="ARCHITECTURE_PARSER.md#c-definitions"), cold_path]
def private old_style_word(var p : CParser; storage : int; first : bool) : int {
    let k = kind(p)
    if (k == int(CTok.NORETURN) && first && p.unit.toks[p.pos - 1].kind == int(CTok.RPAREN)) {
        let at = p.pos
        p.pos++
        attributes(p)
        if (!p.failed) {
            p.pos = at
            fail(p, "'register' as a parameter's storage class")
        }
        return -1
    }
    let joined = k <= int(CTok.THREAD_LOCAL) ? with_storage(storage, k) : storage
    if (joined < 0) {
        fail(p, "a storage class that combines with those before it")
        return -1
    }
    p.param_word = c_parameter_word_with(p, p.param_word, p.pos)
    return joined
}

//! the set `set` of storage classes with the one of kind `k` added, or -1 when C11 6.7.1p2 forbids
//! the pair: one storage class, `_Thread_local` beside `static` or `extern` only; a repeated one
//! stays, as clang takes it with a warning
[arch(at="ARCHITECTURE_PARSER.md#c-declarations")]
def private with_storage(set, k : int) : int {
    let bit = 1 << (k - int(CTok.TYPEDEF))
    let thread = 1 << (int(CTok.THREAD_LOCAL) - int(CTok.TYPEDEF))
    let joined = set | bit
    let others = joined & ~thread
    let static_or_extern = (1 << (int(CTok.STATIC) - int(CTok.TYPEDEF))) | (1 << (int(CTok.EXTERN) - int(CTok.TYPEDEF)))
    let two_classes = (others & (others - 1)) != 0
    let thread_misplaced = (joined & thread) != 0 && (others & ~static_or_extern) != 0
    return two_classes || thread_misplaced ? -1 : joined
}

//! Specifiers and qualifiers at the cursor, as a list; storage classes and function specifiers as
//! `place` allows them. An identifier is a typedef name only while no type specifier
//! came before it; a type specifier that does not combine with those before it is an error.
//! `typed` answers whether a type specifier came.
[arch(at="ARCHITECTURE_PARSER.md#c-typedef-table")]
def private specifiers(var p : CParser; place : CSpecifiers; var typed : bool&) : int {
    var list = CList()
    var set = 0
    var storage = 0
    while (!p.failed) {
        continue if (pass_pragmas(p, CFpPlace.none, false, false))
        let k = kind(p)
        let is_storage = k >= int(CTok.TYPEDEF) && k <= int(CTok.NORETURN)
        if (is_storage && place == CSpecifiers.OLD_STYLE && k != int(CTok.REGISTER)) {
            storage = old_style_word(p, storage, list.head < 0)
            break if (storage < 0)
        } elif (is_storage && place != CSpecifiers.TYPE_NAME && k <= int(CTok.THREAD_LOCAL)) {
            storage = with_storage(storage, k)
            if (storage < 0) {
                fail(p, "a storage class that combines with those before it")
                break
            }
        }
        if (is_storage && place == CSpecifiers.PARAMETER && k != int(CTok.REGISTER)) {
            p.param_word = c_parameter_word_with(p, p.param_word, p.pos)
        }
        let typedef_name = k == int(CTok.IDENTIFIER) && set == 0 && c_is_typedef(p, sym(p))
        let atomic_type = k == int(CTok.ATOMIC) && kind_at(p, 1) == int(CTok.LPAREN)
        if (typedef_name || is_type_keyword(k) || (k >= int(CTok.STRUCT) && k <= int(CTok.ENUM)) || k == int(CTok.TYPEOF) || atomic_type) {
            set = with_specifier(set, k)
            if (set < 0) {
                fail(p, "a type specifier that combines with those before it")
                break
            }
        }
        var n = -1
        if (atomic_type) {
            n = atomic_specifier(p)
        } elif (is_type_keyword(k) || is_qualifier(k) || (is_storage && place != CSpecifiers.TYPE_NAME)) {
            n = node(p, CNode.SPEC_KEYWORD, p.pos, k)
            p.pos++
        } elif (k == int(CTok.IDENTIFIER)) {
            break if (!typedef_name)
            if (sym(p) == p.int128_names.x || sym(p) == p.int128_names.y) {
                refuse(p, "the __int128 type")
                break
            }
            n = node(p, CNode.SPEC_TYPEDEF_NAME, p.pos, 0, sym(p))
            p.pos++
        } elif (k >= int(CTok.STRUCT) && k <= int(CTok.ENUM)) {
            n = tag_specifier(p)
        } elif (k == int(CTok.TYPEOF) || k == int(CTok.ALIGNAS)) {
            n = typeof_or_alignas(p)
        } elif (k == int(CTok.ATTRIBUTE)) {
            n = attribute(p)
        } else {
            let what = refused_word(k)
            if (!empty(what)) {
                refuse(p, what)
            }
            break
        }
        c_append(p.ast, list, n)
    }
    typed = set != 0
    return list.head
}


//! qualifiers and attributes after a `*` or inside `[]`
def private pointer_qualifiers(var p : CParser) : int {
    var list = CList()
    while (!p.failed) {
        let k = kind(p)
        if (is_qualifier(k)) {
            c_append(p.ast, list, node(p, CNode.SPEC_KEYWORD, p.pos, k))
            p.pos++
        } elif (k == int(CTok.ATTRIBUTE)) {
            c_append(p.ast, list, attribute(p))
        } else {
            break
        }
    }
    return list.head
}

//! What a declarator may be: one that names something, an abstract one, or either (a parameter).
enum CDeclarator {
    NAMED
    ABSTRACT
    EITHER
    MEMBER      //!< a named declarator of a struct or union member
}

//! the `(` at the cursor opens a nested declarator, not a parameter list: decided by the first
//! token past any attributes after it - a list only before `)` or a specifier word, as clang decides; a word
//! the parser refuses is refused by name in the list
[arch(at="ARCHITECTURE_PARSER.md#c-type-names")]
def private nested_paren(p : CParser; mode : CDeclarator) : bool {
    return true if (mode == CDeclarator.NAMED || mode == CDeclarator.MEMBER)
    var at = p.pos + 1
    while (at < p.last && p.unit.toks[at].kind == int(CTok.ATTRIBUTE)) {
        at++
        var depth = 0
        while (at < p.last) {
            let k = p.unit.toks[at].kind
            at++
            depth += k == int(CTok.LPAREN) ? 1 : k == int(CTok.RPAREN) ? -1 : 0
            break if (depth == 0)
        }
    }
    let k = p.unit.toks[min(at, p.last)].kind
    return !(k == int(CTok.RPAREN) || (k >= int(CTok.TYPEDEF) && k <= int(CTok.NORETURN)) || type_starts_at(p, at) || !empty(refused_word(k)))
}

//! the `d_name` node of declarator `d`, -1 for an abstract one
def private name_node(ast : CAst; d : int) : int {
    var at = d
    while (at >= 0) {
        return at if (ast.nodes[at].kind == CNode.D_NAME)
        at = ast.nodes[at].a
    }
    return -1
}

//! The name a declarator declares, -1 for an abstract one.
def c_declarator_name(ast : CAst; d : int) : int {
    let name = name_node(ast, d)
    return name < 0 ? -1 : ast.nodes[name].a
}

// false with redefinition error `text` at declarator `d`'s name unless `text` is empty; false once the parse
// has failed, so a declaration binds no name past an error, as the LR reading binds none
def private redefined(var p : CParser; d : int; text : string) : bool {
    return !p.failed if (p.failed || empty(text))
    let at = c_declarator_name_tok(p.ast, d)
    let unended = c_tag_definition_unended(p, at)
    failure(p, at, empty(unended) ? "{c_where(p.unit, at)}: {text}" : unended)
    p.pos = p.last
    return false
}

//! The token of the name a declarator declares, -1 for an abstract one.
def c_declarator_name_tok(ast : CAst; d : int) : int {
    let name = name_node(ast, d)
    return name < 0 ? -1 : ast.nodes[name].tok
}

//! The token of declarator `d`'s name, or where an abstract one would hold it - clang's place for the
//! implicit-int error of a type name or a parameter: in its innermost part, the token after a `*` and its
//! qualifiers and attributes, an array's `[` or the token after a function's `(`; `after`, the token past
//! the specifiers, when `d` is -1.
def c_declarator_place(ast : CAst; d, after : int) : int {
    var at = d
    while (at >= 0) {
        let n = ast.nodes[at]
        return n.tok if (n.kind == CNode.D_NAME)
        if (n.a < 0 && n.kind == CNode.D_POINTER) {
            var place = n.tok + 1
            var q = n.b
            while (q >= 0) {
                place = ast.nodes[q].kind == CNode.ATTRIBUTE ? ast.nodes[q].b + 1 : ast.nodes[q].tok + 1
                q = ast.nodes[q].next
            }
            return place
        } elif (n.a < 0) {
            return n.kind == CNode.D_FUNCTION ? n.tok + 1 : n.d
        }
        at = n.a
    }
    return after
}

//! The type name from token `at` is one clang reads with `expected a type` at the token past its specifiers
//! when they hold no type specifier: `_Atomic`'s, `_Alignas`'s, `__builtin_offsetof`'s,
//! `__builtin_va_arg`'s and `__builtin_types_compatible_p`'s.
def c_type_expected_at(p : CParser; at : int) : bool {
    return false if (at < 2)
    let before = p.unit.toks[at - 1].kind
    let word = p.unit.toks[at - 2].kind
    return (before == int(CTok.COMMA) || (before == int(CTok.LPAREN) && (word == int(CTok.ATOMIC) || word == int(CTok.ALIGNAS)
        || word == int(CTok.OFFSETOF) || word == int(CTok.TYPES_COMPATIBLE))))
}

//! an old-style identifier list (C11 6.7.6.3p3) at the cursor into node `f`, its names ordinary
def private identifier_list(var p : CParser; f : int) {
    var list = CList()
    while (!p.failed) {
        if (kind(p) == int(CTok.IDENTIFIER) && c_is_typedef(p, sym(p))) {
            stop(p, "unexpected type name '{c_spelling(p.unit, p.pos)}': expected identifier")
            break
        } elif (kind(p) != int(CTok.IDENTIFIER)) {
            fail(p, "a parameter name", "expected identifier")
            break
        }
        let at = p.pos
        let redefined = c_identifier_list_redefinition(p, list.head, sym(p))
        c_append(p.ast, list, node(p, CNode.IDENT_PARAM, at, 0, sym(p)))
        p.pos++
        if (!empty(redefined)) {
            failure(p, at, "{c_where(p.unit, at)}: {redefined}")
            p.pos = p.last
            break
        }
        break if (!accept(p, CTok.COMMA))
    }
    p.ast.nodes[f].op = 2
    p.ast.nodes[f].b = list.head
}

//! the bindings the innermost scope, a prototype's, made, kept for function declarator `f` as it
//! closes (`c` the first of its run in `prototype_bindings`, `d` their count): a definition's body
//! is read in that scope again
[arch(at="ARCHITECTURE_PARSER.md#c-definitions")]
def private keep_prototype_scope(var p : CParser; f : int) {
    let mark = p.scopes.marks[length(p.scopes.marks) - 1]
    p.ast.nodes[f].c = length(p.prototype_bindings)
    for (at in range(mark, length(p.scopes.undo))) {
        let sym = p.scopes.undo[at].sym
        p.prototype_bindings |> push(int2(sym, c_prototype_binding(p.scopes.word[sym]))) // nolint:PERF006 - one array for every prototype's run, grown by doubling
    }
    p.ast.nodes[f].d = length(p.prototype_bindings) - p.ast.nodes[f].c
}

//! A token of kind `k` after the first identifier of a named declarator's list keeps it an identifier list, as clang
//! reads it: a `,`, the `)`, or a prefix's end (`prefix`), which stands for the `)`; before any other token the
//! identifier is a parameter's unknown type name.
def names_list(k : int; prefix : bool) : bool => k == int(CTok.COMMA) || k == int(CTok.RPAREN) || (prefix && k == int(CTok.EOF))

//! a function declarator's parameters, in a prototype scope of their own, into node `f`; in a
//! named declarator an identifier no typedef binds opens an old-style identifier list; the attributes
//! right after the `(` that starts an either or abstract declarator change no answer at the first
//! parameter, as clang reads them as the `(`'s before deciding
[arch(at="ARCHITECTURE_PARSER.md#c-type-names")]
def private parameters(var p : CParser; f : int; mode : CDeclarator) {
    var list = CList()
    var variadic = 0
    if ((mode == CDeclarator.NAMED || mode == CDeclarator.MEMBER) && kind(p) == int(CTok.IDENTIFIER) && !c_is_typedef(p, sym(p)) && names_list(kind_at(p, 1), p.prefix)) {
        identifier_list(p, f)
        return
    }
    if (kind(p) != int(CTok.RPAREN) && enter(p)) {
        c_scope_open(p)
        while (!p.failed) {
            if (accept(p, CTok.ELLIPSIS)) {
                if (list.head < 0) {
                    p.pos--
                    stop(p, "ISO C requires a named parameter before '...'")
                }
                variadic = 1
                break
            }
            let at = p.pos
            var typed = false
            let specs = specifiers(p, CSpecifiers.PARAMETER, typed)
            let word = p.param_word
            if (word > 0) {
                p.param_word = 0
            }
            let lead = specs >= 0 && !typed && list.head < 0 && p.ast.nodes[f].a < 0 && attributes_only(p.ast, specs)
            if (lead) {
                stop(p, "argument required after attribute")
                break
            } elif (specs < 0) {
                fail(p, "a parameter declaration", MISSING_PARAM)
                break
            } elif (!typed && kind(p) == int(CTok.UNKNOWN)) {
                if (word > 0) {
                    refuse_parameter_word(p, word)
                }
                missing_parameter(p, at, specs)
                break
            } elif (!typed && kind(p) == int(CTok.IDENTIFIER) && !continues_declarator(kind_at(p, 1))) {
                stop(p, "unknown type name '{c_spelling(p.unit, p.pos)}'")
                break
            }
            let d = declarator(p, CDeclarator.EITHER)
            if (d < 0 && !typed && !p.failed && attributes_only(p.ast, specs)) {
                missing_parameter(p, at, specs)
                break
            }
            let attrs = attributes(p)
            if (word > 0) {
                refuse_parameter_word(p, word)
            }
            let name = c_declarator_name(p.ast, d)
            let bound = bound_here(p, name)
            if (bound && typed && !p.failed) {
                redefined(p, d, c_parameter_redefinition(p, c_declarator_name_tok(p.ast, d)))
            }
            c_declare(p, name, CBinding.ORDINARY)
            break if (!typed && untyped_parameter(p, d))
            array_context(p, d, true)
            c_append(p.ast, list, node(p, CNode.PARAM, at, 0, specs, d, attrs))
            break if (!accept(p, CTok.COMMA) || closes_at_end(p, CTok.RPAREN))
        }
        keep_prototype_scope(p, f)
        c_scope_close(p)
        leave(p)
    }
    p.ast.nodes[f].op = variadic
    p.ast.nodes[f].b = list.head
}

// declarator `d` ends at its name or with nothing, through parentheses
def private ends_here(p : CParser; d : int) : bool {
    var at = d
    while (at >= 0 && p.ast.nodes[at].kind == CNode.D_PAREN) {
        at = p.ast.nodes[at].a
    }
    return at < 0 || p.ast.nodes[at].kind == CNode.D_NAME
}

//! the array declarators of `d` checked against where they stand (C11 6.7.6.2p1, 6.7.6.3p7): a
//! qualifier or `static` only in a parameter's outermost array, `[*]` only in a parameter's;
//! `in_param` for a parameter's declarator; `star_ok` false where `[*]` is clang's error even there,
//! in a definition's own parameters (`defines`) and an old-style declaration list. A function
//! declarator's own parameters were checked where they were read
[arch(at="ARCHITECTURE_PARSER.md#c-type-names")]
def private array_context(var p : CParser; d : int; in_param : bool; star_ok : bool = true; defines : bool = false) {
    var at = d
    var star = -1
    while (!p.failed && at >= 0) {
        let n = p.ast.nodes[at]
        if (n.kind == CNode.D_ARRAY && ((n.op & 1) != 0 || n.c >= 0) && !(in_param && ends_here(p, n.a))) {
            p.pos = n.d
            refuse(p, "a qualifier or 'static' in an array declarator outside a parameter's outermost array")
        } elif (n.kind == CNode.D_ARRAY && (n.op & 2) != 0 && !(in_param && star_ok) && !defines) {
            p.pos = n.d
            stop(p, "star modifier used outside of function prototype")
        } elif (n.kind == CNode.D_ARRAY && (n.op & 2) != 0 && !star_ok && star < 0) {
            star = n.d
        }
        at = n.kind == CNode.D_NAME ? -1 : n.a
    }
    if (!p.failed && star >= 0) {
        unbound_star(p, d, star)
    }
}

//! clang's error at a `[*]` in definition parameter declarator `d`: at its name, or at the first
//! bracket of an abstract one, the `[*]`'s own (`star`) where none ends it
def private unbound_star(var p : CParser; d, star : int) {
    p.pos = c_declarator_name_tok(p.ast, d)
    var at = d
    while (p.pos < 0 && at >= 0) {
        let n = p.ast.nodes[at]
        p.pos = n.kind == CNode.D_ARRAY && n.a < 0 ? n.d : -1
        at = n.a
    }
    p.pos = p.pos < 0 ? star : p.pos
    stop(p, "variable length array must be bound in function definition")
}

//! the array and function suffixes after the direct declarator `inner`
def private declarator_suffixes(var p : CParser; first : int; mode : CDeclarator) : int {
    var inner = first
    while (!p.failed) {
        let at = start_of(p, inner)
        let bracket = p.pos
        if (accept(p, CTok.LBRACKET)) {
            var static_at = p.pos
            var flags = accept(p, CTok.STATIC) ? 1 : 0
            let quals = pointer_qualifiers(p)
            if (flags == 0) {
                static_at = p.pos
                flags = accept(p, CTok.STATIC) ? 1 : 0
            }
            var size = -1
            let star = kind(p) == int(CTok.STAR) && kind_at(p, 1) == int(CTok.RBRACKET)
            if (flags == 1 && (star || kind(p) == int(CTok.RBRACKET))) {
                p.pos = static_at
                stop(p, star ? "'static' may not be used with an unspecified variable length array size" : "'static' may not be used without an array size")
            } elif (star) {
                flags |= 2
                p.pos++
            } elif (kind(p) != int(CTok.RBRACKET)) {
                size = c_assignment(p)
            }
            inner = closing(p, CTok.RBRACKET, node(p, CNode.D_ARRAY, at, flags, inner, size, quals))
            p.ast.nodes[inner].d = bracket
        } elif (accept(p, CTok.LPAREN)) {
            let n = node(p, CNode.D_FUNCTION, at, 0, inner)
            parameters(p, n, mode)
            take(p, CTok.RPAREN)
            inner = n
        } else {
            break
        }
    }
    return inner
}

//! A declarator of `mode` at the cursor; an abstract one with nothing in it is -1.
[arch(at="ARCHITECTURE_PARSER.md#c-type-names")]
def private declarator(var p : CParser; mode : CDeclarator) : int {
    let at = p.pos
    var inner = -1
    if (kind(p) == int(CTok.STAR)) {
        return -1 if (!enter(p))
        p.pos++
        let quals = pointer_qualifiers(p)
        inner = node(p, CNode.D_POINTER, at, 0, declarator(p, mode), quals)
        leave(p)
        return inner
    }
    if (kind(p) == int(CTok.IDENTIFIER) && mode != CDeclarator.ABSTRACT) {
        inner = node(p, CNode.D_NAME, at, 0, sym(p))
        p.pos++
    } elif (kind(p) == int(CTok.LPAREN) && nested_paren(p, mode)) {
        return -1 if (!enter(p))
        p.pos++
        let attrs = attributes(p)
        inner = node(p, CNode.D_PAREN, at, 0, declarator(p, mode), attrs)
        if (mode == CDeclarator.ABSTRACT && !p.failed && kind(p) == int(CTok.IDENTIFIER)) {
            stop(p, "type-id cannot have a name")
        }
        take(p, CTok.RPAREN)
        leave(p)
    } elif (mode == CDeclarator.NAMED || mode == CDeclarator.MEMBER) {
        fail(p, "a declarator", mode == CDeclarator.MEMBER ? "expected member name or ';' after declaration specifiers" : "expected identifier or '('")
        return -1
    }
    return declarator_suffixes(p, inner, mode)
}

//! A type name at the cursor (C11 6.7.7): specifiers and qualifiers, then an abstract declarator;
//! `in_parens` when a `)` closes it (a cast, `sizeof`, `typeof`), whose missing type at a bad byte is
//! clang's `expected ')'`, not `expected a type`
def c_type_name(var p : CParser; in_parens : bool = false) : int {
    let at = p.pos
    return -1 if (!enter(p))
    var typed = false
    let specs = specifiers(p, CSpecifiers.TYPE_NAME, typed)
    var n = -1
    if (specs < 0) {
        fail(p, "a type name", "expected a type")
    } elif (!typed && kind(p) == int(CTok.UNKNOWN)) {
        stop(p, in_parens ? "expected ')'" : "expected a type")
    } elif (!typed && c_type_expected_at(p, at)) {
        stop(p, "expected a type")
    } else {
        let d = declarator(p, CDeclarator.ABSTRACT)
        array_context(p, d, false)
        n = typed || !untyped_type_name(p, d) ? node(p, CNode.TYPE_NAME, at, 0, specs, d) : -1
    }
    leave(p)
    return n
}

//! the encoding string literal token `t` names by its prefix: 0 an ordinary one (a raw one too),
//! 1 `u8`, 2 `u`, 3 `U`, 4 `L`
def private literal_prefix(p : CParser; t : int) : int {
    let first = c_byte(p.unit, t, 0)
    if (first == 'L') {
        return 4
    } elif (first == 'U') {
        return 3
    } elif (first == 'u') {
        return c_byte(p.unit, t, 1) == '8' ? 1 : 2
    }
    return 0
}

//! one string literal expression: adjacent literals, left for a later pass to join; their encoding is
//! the one their prefixed literals name, and a prefix that differs from an earlier one is clang's
//! concatenation error at its literal
def private string_literal(var p : CParser) : int {
    let at = p.pos
    var prefix = 0
    while (kind(p) == int(CTok.STRING_LITERAL)) {
        let own = literal_prefix(p, p.pos)
        if (own != 0 && prefix != 0 && own != prefix) {
            stop(p, "unsupported non-standard concatenation of string literals")
            return -1
        }
        prefix = own != 0 ? own : prefix
        p.pos++
    }
    return node(p, CNode.STRING, at, 0, at, p.pos - at)
}

//! `.member` and `[index]` designators, as a list; `range` allows GNU `[first ... last]`
def private designators(var p : CParser; gnu_range : bool) : int {
    var list = CList()
    while (!p.failed) {
        let at = p.pos
        if (accept(p, CTok.PERIOD)) {
            if (kind(p) != int(CTok.IDENTIFIER)) {
                fail(p, "a member name", gnu_range ? "expected a field designator, such as '.field = 4'" : "expected identifier")
                break
            }
            c_append(p.ast, list, node(p, CNode.DESIG_FIELD, at, 0, sym(p)))
            p.pos++
        } elif (accept(p, CTok.LBRACKET)) {
            let first = c_constant_expression(p)
            let last = gnu_range && accept(p, CTok.ELLIPSIS) ? c_constant_expression(p) : -1
            take(p, CTok.RBRACKET)
            c_append(p.ast, list, node(p, CNode.DESIG_INDEX, at, 0, first, last))
        } else {
            break
        }
    }
    return list.head
}

//! `{ [designators =] initializer, ... [,] }` at the cursor
def private init_list(var p : CParser) : int {
    let at = p.pos
    return -1 if (!enter(p))
    p.pos++
    var items = CList()
    while (!p.failed && kind(p) != int(CTok.RBRACE)) {
        let item_at = p.pos
        var desigs = designators(p, true)
        if (desigs >= 0) {
            take(p, CTok.ASSIGN, "expected '=' or another designator")
        } elif (kind(p) == int(CTok.IDENTIFIER) && kind_at(p, 1) == int(CTok.COLON)) {
            // the old GNU `member:`, the designator `.member =`
            desigs = node(p, CNode.DESIG_FIELD, p.pos, 0, sym(p))
            p.pos += 2
        }
        let run = desigs < 0 ? embed_item(p) : 0
        if (run > 0) {
            embed_items(p, items, run)
        } else {
            let value = kind(p) == int(CTok.LBRACE) ? init_list(p) : c_assignment(p)
            c_append(p.ast, items, node(p, CNode.INIT_ITEM, item_at, 0, desigs, value))
        }
        break if (!accept(p, CTok.COMMA))
    }
    leave(p)
    return closing(p, CTok.RBRACE, node(p, CNode.INIT_LIST, at, 0, items.head))
}

//! the count of numbers of the `#embed` byte list the cursor starts: clang's `EmbedExpr`, an
//! initializer item of its own; 0 for any other token
[arch(at="ARCHITECTURE_INITS.md#c-inits-embed")]
def private embed_item(p : CParser) : int {
    let first = p.unit.toks[p.pos]
    return 0 if (first.kind != int(CTok.INT_CONSTANT) || first.spelled != PpSpelled.source)
    for (run in p.unit.pp.embed_runs) {
        if (run.buffer == first.buffer && run.first == first.at) {
            var t = p.pos
            var count = 1
            while (t < p.last && p.unit.toks[t].buffer == run.buffer && p.unit.toks[t].at + p.unit.toks[t].len < run.stop) {
                t++
                count += p.unit.toks[t].kind == int(CTok.INT_CONSTANT) ? 1 : 0
            }
            return count
        }
    }
    return 0
}

//! `file:line:col` of the `#` of the `#embed` whose byte list token `t` starts - clang's place of the
//! `EmbedExpr` it makes; `t`'s own place for any other token
[arch(at="ARCHITECTURE_INITS.md#c-inits-embed")]
def c_embed_where(p : CParser; t : int) : string {
    let first = p.unit.toks[t]
    for (run in p.unit.pp.embed_runs) {
        if (first.spelled == PpSpelled.source && run.buffer == first.buffer && run.first == first.at) {
            return "{c_file_name(p.unit, first.file)}:{first.line + run.hash_lines}:{run.hash_col}"
        }
    }
    return c_where(p.unit, t)
}

//! the `count` numbers of the `#embed` byte list at the cursor as items of `items`, the first
//! marked with the count (a one-byte list's number marked an `unsigned char` literal); the item
//! ends there, so a token after it other than `,` or `}` is clang's `expected '}'`
def private embed_items(var p : CParser; var items : CList; count : int) {
    for (k in range(count)) {
        if (k > 0) {
            p.pos++
        }
        let value = node(p, CNode.INT, p.pos, count == 1 ? 1 : 0, p.pos)
        p.ast.nodes[value].last = p.pos
        c_append(p.ast, items, node(p, CNode.INIT_ITEM, p.pos, k == 0 ? count : 0, -1, value))
        p.pos++
    }
    if (kind(p) != int(CTok.COMMA) && kind(p) != int(CTok.RBRACE)) {
        stop(p, "expected '\}'")
    }
}

def private postfix(var p : CParser; first : int) : int {
    var lhs = first
    while (!p.failed) {
        let at = start_of(p, lhs)
        let k = kind(p)
        if (accept(p, CTok.LBRACKET)) {
            let index = c_expression(p)
            lhs = closing(p, CTok.RBRACKET, quick_node(p, CNode.INDEX, at, 0, lhs, index, -1, true))
        } elif (accept(p, CTok.LPAREN)) {
            var args = CList()
            if (kind(p) != int(CTok.RPAREN)) {
                c_append(p.ast, args, c_assignment(p))
                while (!p.failed && accept(p, CTok.COMMA)) {
                    c_append(p.ast, args, c_assignment(p))
                }
            }
            lhs = closing(p, CTok.RPAREN, expr_node(p, CNode.CALL, at, 0, lhs, args.head))
        } elif (k == int(CTok.PERIOD) || k == int(CTok.ARROW)) {
            p.pos++
            if (kind(p) != int(CTok.IDENTIFIER)) {
                fail(p, "a member name", "expected identifier")
                break
            }
            let name = sym(p)
            p.pos++
            lhs = quick_node(p, CNode.MEMBER, at, k, lhs, name, p.pos - 1, false)
        } elif (k == int(CTok.INC) || k == int(CTok.DEC)) {
            p.pos++
            lhs = quick_node(p, CNode.POSTFIX, at, k, lhs, -1, p.pos - 1, false)
        } else {
            break
        }
    }
    return lhs
}

//! `(T){...}` after its type name `t`, the cursor at `{`; postfix operators may follow it
def private compound_literal(var p : CParser; at, t : int) : int {
    let list = init_list(p)
    return postfix(p, expr_node(p, CNode.COMPOUND_LITERAL, at, 0, t, list))
}

//! `__builtin_offsetof(T, member-designator)`, the cursor past the keyword
def private offsetof_expr(var p : CParser; at : int) : int {
    take(p, CTok.LPAREN)
    let t = c_type_name(p)
    if (!p.failed && kind(p) == int(CTok.UNKNOWN)) {
        missing(p, "expected ','")
        return -1
    }
    take(p, CTok.COMMA, "expected ','")
    var path = CList()
    if (kind(p) != int(CTok.IDENTIFIER)) {
        fail(p, "a member name", "expected identifier")
        return -1
    }
    c_append(p.ast, path, node(p, CNode.DESIG_FIELD, p.pos, 0, sym(p)))
    p.pos++
    c_append(p.ast, path, designators(p, false))
    take(p, CTok.RPAREN)
    return expr_node(p, CNode.OFFSETOF, at, 0, t, path.head)
}

def private primary(var p : CParser) : int {
    let at = p.pos
    let k = kind(p)
    if (k == int(CTok.IDENTIFIER) && !c_is_typedef(p, sym(p))) {
        p.pos++
        return node(p, CNode.IDENT, at, 0, p.unit.toks[at].sym)
    } elif (k == int(CTok.INT_CONSTANT) || k == int(CTok.FLOAT_CONSTANT) || k == int(CTok.CHAR_CONSTANT) || k == int(CTok.FUNC_NAME)) {
        p.pos++
        let kinds = fixed_array(CNode.INT, CNode.FLOAT, CNode.CHAR)
        return node(p, k == int(CTok.FUNC_NAME) ? CNode.FUNC_NAME : kinds[k - int(CTok.INT_CONSTANT)], at, 0, at)
    } elif (k == int(CTok.STRING_LITERAL)) {
        return string_literal(p)
    } elif (k == int(CTok.LPAREN)) {
        if (kind_at(p, 1) == int(CTok.LBRACE)) {
            p.pos++
            let inner = compound(p)
            take(p, CTok.RPAREN)
            return node(p, CNode.STMT_EXPR, at, 0, inner)
        }
        p.pos++
        let e = c_expression(p)
        return closing(p, CTok.RPAREN, quick_node(p, CNode.PAREN, at, 0, e, -1, -1, false))
    } elif (k == int(CTok.VA_ARG)) {
        p.pos++
        take(p, CTok.LPAREN)
        let e = c_assignment(p)
        take(p, CTok.COMMA, "expected ','")
        let t = c_type_name(p)
        take_plain(p, CTok.RPAREN)
        return expr_node(p, CNode.VA_ARG, at, 0, e, t)
    } elif (k == int(CTok.OFFSETOF)) {
        p.pos++
        return offsetof_expr(p, at)
    } elif (k == int(CTok.TYPES_COMPATIBLE)) {
        p.pos++
        take(p, CTok.LPAREN)
        let first = c_type_name(p)
        take(p, CTok.COMMA, "expected ')'")
        let second = c_type_name(p)
        take(p, CTok.RPAREN)
        return expr_node(p, CNode.TYPES_COMPATIBLE, at, 0, first, second)
    }
    let what = refused_word(k)
    if (!empty(what)) {
        refuse(p, what)
    } else {
        if (!p.failed) {
            failure(p, p.pos, c_missing_expression(p, p.pos))
        }
        p.pos = p.last
    }
    return -1
}

//! clang's error at token `t` right after `sizeof`, `_Alignof` or `__alignof__` of a parenthesised type name, where
//! the unary expression takes no postfix operator: `.` or `->`, or `[`, `(`, `++` or `--` not first on its line
//! (`CToken.at_bol`, where clang leaves the token to what follows), is `expression cannot be followed by a postfix
//! '<op>' operator; add parentheses`; "" for any other token
[arch(at="ARCHITECTURE_PARSER.md#c-expressions")]
def c_postfix_after_type_operand(unit : CUnit; t : int) : string {
    let k = unit.toks[t].kind
    let postfix = (k == int(CTok.PERIOD) || k == int(CTok.ARROW)
        || ((k == int(CTok.LBRACKET) || k == int(CTok.LPAREN) || k == int(CTok.INC) || k == int(CTok.DEC)) && !unit.toks[t].at_bol))
    return postfix ? "expression cannot be followed by a postfix '{c_spelling(unit, t)}' operator; add parentheses" : ""
}

//! `sizeof`, `_Alignof` or `__alignof__` at `at`, the cursor past it: of a parenthesised type name, a postfix operator
//! after it refused (`c_postfix_after_type_operand`), or of an expression, a compound literal included
[arch(at="ARCHITECTURE_PARSER.md#c-expressions")]
def private size_or_align(var p : CParser; at, k : int) : int {
    let is_size = k == int(CTok.SIZEOF)
    let op = is_size ? 0 : k
    if (kind(p) == int(CTok.LPAREN) && p.unit.toks[min(p.pos + 1, p.last)].kind != int(CTok.ALIGNAS) && type_starts_at(p, p.pos + 1)) {
        let lp = p.pos
        p.pos++
        let t = c_type_name(p, true)
        take(p, CTok.RPAREN)
        if (kind(p) != int(CTok.LBRACE)) {
            let postfix = p.failed ? "" : c_postfix_after_type_operand(p.unit, p.pos)
            if (!empty(postfix)) {
                stop(p, postfix)
                return -1
            }
            return expr_node(p, is_size ? CNode.SIZEOF_TYPE : CNode.ALIGNOF_TYPE, at, op, t)
        }
        let lit = compound_literal(p, lp, t)
        return expr_node(p, is_size ? CNode.SIZEOF_EXPR : CNode.ALIGNOF_EXPR, at, op, lit)
    }
    let e = unary(p)
    return expr_node(p, is_size ? CNode.SIZEOF_EXPR : CNode.ALIGNOF_EXPR, at, op, e)
}

//! `k` starts a unary expression by a prefix operator or keyword
//! a compound literal where a unary expression stands (the operand of `++`, `--`, `sizeof`): `(`, a
//! type name, `)` and the `{` a cast would not need
def private paren_compound_literal(var p : CParser) : int {
    let at = p.pos
    return -1 if (!enter(p))
    p.pos++
    let t = c_type_name(p, true)
    take(p, CTok.RPAREN)
    var n = -1
    if (kind(p) == int(CTok.LBRACE)) {
        n = compound_literal(p, at, t)
    } else {
        fail(p, "'\{' after a parenthesised type name")
    }
    leave(p)
    return n
}

def private is_prefix(k : int) : bool {
    return (k == int(CTok.INC) || k == int(CTok.DEC) || k == int(CTok.AMP) || k == int(CTok.STAR) || k == int(CTok.PLUS)
        || k == int(CTok.MINUS) || k == int(CTok.TILDE) || k == int(CTok.EXCLAIM) || k == int(CTok.SIZEOF)
        || k == int(CTok.ALIGNOF) || k == int(CTok.GNU_ALIGNOF) || k == int(CTok.EXTENSION))
}

def private unary(var p : CParser) : int {
    let at = p.pos
    let k = kind(p)
    if (k == int(CTok.AND_AND)) {
        refuse(p, "a label address (&&label)")
        return -1
    } elif (k == int(CTok.LPAREN) && p.unit.toks[min(p.pos + 1, p.last)].kind != int(CTok.ALIGNAS) && type_starts_at(p, p.pos + 1)) {
        return paren_compound_literal(p)
    } elif (!is_prefix(k)) {
        return postfix(p, primary(p))
    }
    return -1 if (!enter(p))
    var n = -1
    if (k == int(CTok.INC) || k == int(CTok.DEC)) {
        p.pos++
        n = quick_node(p, CNode.UNARY, at, k, unary(p), -1, -1, false)
    } elif (k != int(CTok.SIZEOF) && k != int(CTok.ALIGNOF) && k != int(CTok.GNU_ALIGNOF) && k != int(CTok.EXTENSION)) {
        p.pos++
        n = quick_node(p, CNode.UNARY, at, k, cast_expr(p), -1, -1, false)
    } elif (k == int(CTok.SIZEOF) || k == int(CTok.ALIGNOF) || k == int(CTok.GNU_ALIGNOF)) {
        p.pos++
        n = size_or_align(p, at, k)
    } else {
        p.pos++
        n = expr_node(p, CNode.EXTENSION, at, 0, cast_expr(p))
    }
    leave(p)
    return n
}

//! a cast `(T) e` or a compound literal `(T){...}` when a type name follows the `(`, else a unary
//! expression
[arch(at="ARCHITECTURE_PARSER.md#c-expressions")]
def private cast_expr(var p : CParser) : int {
    return unary(p) if (kind(p) != int(CTok.LPAREN) || p.unit.toks[min(p.pos + 1, p.last)].kind == int(CTok.ALIGNAS) || !type_starts_at(p, p.pos + 1))
    let at = p.pos
    return -1 if (!enter(p))
    p.pos++
    let t = c_type_name(p, true)
    take(p, CTok.RPAREN)
    var n = -1
    if (kind(p) == int(CTok.LBRACE)) {
        n = compound_literal(p, at, t)
    } else {
        n = quick_node(p, CNode.CAST, at, 0, t, cast_expr(p), -1, true)
    }
    leave(p)
    return n
}

//! the binding level of binary operator `k` (C11 6.5.5 to 6.5.14), 0 for a token that is none
def private binary_level(k : int) : int {
    if (k == int(CTok.STAR) || k == int(CTok.SLASH) || k == int(CTok.PERCENT)) {
        return 10
    } elif (k == int(CTok.PLUS) || k == int(CTok.MINUS)) {
        return 9
    } elif (k == int(CTok.SHL) || k == int(CTok.SHR)) {
        return 8
    } elif (k == int(CTok.LESS) || k == int(CTok.GREATER) || k == int(CTok.LE) || k == int(CTok.GE)) {
        return 7
    } elif (k == int(CTok.EQ) || k == int(CTok.NE)) {
        return 6
    } elif (k == int(CTok.AMP)) {
        return 5
    } elif (k == int(CTok.CARET)) {
        return 4
    } elif (k == int(CTok.PIPE)) {
        return 3
    } elif (k == int(CTok.AND_AND)) {
        return 2
    }
    return k == int(CTok.OR_OR) ? 1 : 0
}

//! the operator on top of `p.operators` applied to the two operands on top of `p.operands`
def private reduce(var p : CParser) {
    let top = length(p.operands) - 1
    let lhs = p.operands[top - 1]
    let rhs = p.operands[top]
    let at = p.operators[length(p.operators) - 1]
    p.operators |> pop()
    p.operands |> pop()
    let n = quick_node(p, CNode.BINARY, start_of(p, lhs), p.unit.toks[at].kind, lhs, rhs, at, true)
    p.operands[top - 1] = n
}

//! the cursor at a prefix's end (`c_parse_prefix`)
def private at_prefix_end(p : CParser) : bool => p.prefix && kind(p) == int(CTok.EOF)

//! the operands `waiting` a prefix's end leaves before an operator's right operand, each read whole,
//! as one open node (`CParser.open_nodes`) of kind `CALL` - not past an error - its first operand the
//! callee and the rest the arguments: the builder builds each and no operator over them, as clang's
//! Sema built each and none of the operators waiting on them
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-first-error")]
def private cut_operands(var p : CParser; waiting : array<int>) : int {
    var rest = CList()
    for (i in range(1, length(waiting))) {
        c_append(p.ast, rest, waiting[i])
    }
    let n = expr_node(p, CNode.CALL, p.pos, 0, empty(waiting) ? -1 : waiting[0], rest.head)
    if (!p.failed) {
        p.open_nodes[n] = true
    }
    return n
}

//! the left-associative binary operators by operator precedence over explicit stacks, so a binary
//! expression of any shape costs no recursion: an operator waits on `p.operators` until one that
//! binds no tighter follows it
[arch(at="ARCHITECTURE_PARSER.md#c-expressions")]
def private binary(var p : CParser) : int {
    let base = length(p.operators)
    let base_operands = length(p.operands)
    return cut_operands(p, array<int>()) if (at_prefix_end(p))
    let first = cast_expr(p)
    p.operands |> push(first)
    while (!p.failed) {
        let k = kind(p)
        let level = binary_level(k)
        break if (level == 0)
        while (length(p.operators) > base && binary_level(p.unit.toks[p.operators[length(p.operators) - 1]].kind) >= level) {
            reduce(p)
        }
        break if (p.failed)
        p.operators |> push(p.pos)
        p.pos++
        if (at_prefix_end(p)) {
            var inscope waiting <- [for (i in range(base_operands, length(p.operands))); p.operands[i]]
            p.operands |> resize(base_operands)
            p.operators |> resize(base)
            return cut_operands(p, waiting)
        }
        let operand = cast_expr(p)
        p.operands |> push(operand)
    }
    while (length(p.operators) > base) {
        reduce(p)
    }
    let result = p.operands[length(p.operands) - 1]
    p.operands |> pop()
    return result
}

def private conditional(var p : CParser) : int {
    let c = binary(p)
    return c if (p.failed || !accept(p, CTok.QUESTION))
    return cut_operands(p, [c]) if (at_prefix_end(p))
    let then_value = kind(p) != int(CTok.COLON) ? c_expression(p) : -1
    take(p, CTok.COLON)
    return -1 if (!enter(p))
    let else_value = conditional(p)
    leave(p)
    return expr_node(p, CNode.COND, start_of(p, c), 0, c, then_value, else_value)
}

//! A constant expression at the cursor (C11 6.6): a conditional expression, one nesting level.
[arch(at="ARCHITECTURE_PARSER.md#c-parser-errors")]
def c_constant_expression(var p : CParser) : int {
    return -1 if (!enter(p))
    let n = conditional(p)
    leave(p)
    return n
}

def private is_assign_op(k : int) : bool => k == int(CTok.ASSIGN) || (k >= int(CTok.MUL_ASSIGN) && k <= int(CTok.OR_ASSIGN))

//! An assignment expression at the cursor (C11 6.5.16); its left operand is not checked here.
[arch(at="ARCHITECTURE_PARSER.md#c-parser-errors")]
def c_assignment(var p : CParser) : int {
    return -1 if (!enter(p))
    var n = conditional(p)
    let k = kind(p)
    if (!p.failed && is_assign_op(k)) {
        let at = p.pos
        p.pos++
        let rhs = c_assignment(p)
        n = quick_node(p, CNode.ASSIGN, start_of(p, n), k, n, rhs, at, true)
    }
    leave(p)
    return n
}

//! An expression at the cursor (C11 6.5.17): assignments joined by the comma operator.
def c_expression(var p : CParser) : int {
    var lhs = c_assignment(p)
    while (!p.failed && accept(p, CTok.COMMA)) {
        let at = p.pos - 1
        let rhs = c_assignment(p)
        lhs = quick_node(p, CNode.BINARY, start_of(p, lhs), int(CTok.COMMA), lhs, rhs, at, true)
    }
    return lhs
}

//! The constructs complete when the first error was raised (`cut`) read again as a unit: the tokens
//! the parser took before it, else the tokens before the item it was reading, each construct left open
//! closed where the prefix ends (`closes_at_end`); the unit node, -1 when nothing comes before the error
//! or neither prefix parses. The tokens and the tree are the prefix's; the error and its place stay the
//! unit's. `read` reads each prefix as a unit: `c_unit`, or the LR grammar's unit entry
//! (`ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch`).
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-first-error")]
def c_parse_prefix(var p : CParser; msvc : bool; read : block<(var q : CParser) : int>) : int {
    return -1 if (!p.failed)
    let failed_at = p.failed_at
    let err = p.err
    let cut = p.cut
    let refusal = p.refusal
    var inscope whole <- p.unit.toks
    var u = -1
    for (n in fixed_array(cut.y, cut.x)) {
        continue if (n <= 0 || u >= 0)
        p.unit.toks |> clear()
        p.unit.toks |> reserve(n + 1)
        for (t in range(n)) {
            p.unit.toks |> push(whole[t])
        }
        p.unit.toks |> push(whole[length(whole) - 1])
        p.refusal = ""
        parser_reset(p, true, msvc)
        p.prefix = true
        let at = invoke(read, p)
        p.prefix = false
        u = p.failed ? -1 : at
    }
    p.failed = true
    p.failed_at = failed_at
    p.err = err
    p.cut = cut
    p.refusal = refusal
    return u
}

//! The end of the unit at the cursor, or an error naming the token there, then a held refusal.
def c_expect_end(var p : CParser) {
    if (!p.failed && kind(p) != int(CTok.EOF)) {
        fail(p, "end of input")
    }
    raise_refusal(p)
}

//! The function declarator a declarator applies to its name through parentheses only: the one a
//! function definition's parameters come from; -1 when there is none.
def c_name_function(ast : CAst; d : int) : int {
    var at = d
    while (at >= 0) {
        let n = ast.nodes[at]
        if (n.kind == CNode.D_FUNCTION) {
            var inner = n.a
            while (inner >= 0 && ast.nodes[inner].kind == CNode.D_PAREN) {
                inner = ast.nodes[inner].a
            }
            return at if (inner >= 0 && ast.nodes[inner].kind == CNode.D_NAME)
        }
        return -1 if (n.kind == CNode.D_NAME)
        at = n.a
    }
    return -1
}

//! The type facts (`C_SPEC_FACTS`) of declarator `d` - named, abstract, or -1 for none: `C_SPEC_FUNCTION` where the
//! derivation nearest its name is a function declarator, its specifiers' facts in storage set `storage` where it derives none.
def c_type_facts(ast : CAst; d, storage : int) : int {
    var near = CNode.D_NAME
    var at = d
    while (at >= 0 && ast.nodes[at].kind != CNode.D_NAME) {
        near = ast.nodes[at].kind != CNode.D_PAREN ? ast.nodes[at].kind : near
        at = ast.nodes[at].a
    }
    return near == CNode.D_NAME ? storage & C_SPEC_FACTS : near == CNode.D_FUNCTION ? C_SPEC_FUNCTION : 0
}

//! The type facts of `typeof` specifier node `n`: a type name's (`c_type_facts`), an ordinary name's word's, in
//! parentheses or none; `C_SPEC_UNKNOWN` for any other expression.
def c_typeof_facts(p : CParser; n : int) : int {
    let kind = p.ast.nodes[n].kind
    var at = p.ast.nodes[n].a
    return at >= 0 ? c_type_facts(p.ast, p.ast.nodes[at].b, storage_set(p, p.ast.nodes[at].a)) : 0 if (kind == CNode.SPEC_TYPEOF_TYPE)
    while (at >= 0 && p.ast.nodes[at].kind == CNode.PAREN) {
        at = p.ast.nodes[at].a
    }
    let sym = at >= 0 && kind == CNode.SPEC_TYPEOF_EXPR && p.ast.nodes[at].kind == CNode.IDENT ? p.ast.nodes[at].a : -1
    let word = sym >= 0 && sym < length(p.scopes.word) ? p.scopes.word[sym] : 0
    return (word & C_SCOPE_KIND) == int(CBinding.ORDINARY) ? (word & C_SCOPE_FACTS) << 8 : C_SPEC_UNKNOWN
}

// the storage classes the specifier list `specs` holds, in `with_storage`'s bits, and `C_SPEC_FUNCTION`
def private storage_set(p : CParser; specs : int) : int {
    var set = 0
    var at = specs
    while (at >= 0) {
        let op = p.ast.nodes[at].op
        let kind = p.ast.nodes[at].kind
        if (kind == CNode.SPEC_KEYWORD && op >= int(CTok.TYPEDEF) && op <= int(CTok.THREAD_LOCAL)) {
            set |= 1 << (op - int(CTok.TYPEDEF))
        } elif (kind == CNode.SPEC_TYPEDEF_NAME) {
            set |= (p.scopes.word[p.ast.nodes[at].a] & C_SCOPE_FACTS) << 8
        } elif (kind == CNode.SPEC_TYPEOF_EXPR || kind == CNode.SPEC_TYPEOF_TYPE) {
            set |= c_typeof_facts(p, at)
        }
        at = p.ast.nodes[at].next
    }
    return set
}

//! the first old-style identifier list in declarator `d`, -1 when it has none
def private identifier_list_in(ast : CAst; d : int) : int {
    var at = d
    while (at >= 0) {
        let n = ast.nodes[at]
        return at if (n.kind == CNode.D_FUNCTION && n.op == 2)
        return -1 if (n.kind == CNode.D_NAME)
        at = n.a
    }
    return -1
}

//! `_Static_assert(condition, message)` and its `;`, the cursor at the keyword; the message is
//! optional, as clang takes it under gnu17
def private static_assert_decl(var p : CParser) : int {
    let at = p.pos
    p.pos++
    take(p, CTok.LPAREN)
    let condition = c_constant_expression(p)
    var message = -1
    if (!p.failed && kind(p) == int(CTok.UNKNOWN)) {
        missing(p, "expected ','")
        return -1
    } elif (accept(p, CTok.COMMA)) {
        if (kind(p) != int(CTok.STRING_LITERAL)) {
            fail(p, "a string literal", "expected string literal for diagnostic message in static_assert")
            return -1
        }
        message = string_literal(p)
    } elif (!p.failed && kind(p) != int(CTok.RPAREN) && (kind(p) != int(CTok.EOF) || !p.prefix)) {
        missing(p, "expected ','")
        return -1
    }
    take(p, CTok.RPAREN)
    take_semi(p, "after '_Static_assert'")
    return node(p, CNode.STATIC_ASSERT, at, 0, condition, message)
}

//! adjacent string literals at the cursor as one string node, ordinary or raw: the text an asm
//! label, template, constraint or clobber takes; -1 and clang's error at the token after them for
//! a wide or a Unicode one
def private asm_literal(var p : CParser) : int {
    if (kind(p) != int(CTok.STRING_LITERAL)) {
        fail(p, "a string literal", "expected string literal in 'asm'")
        return -1
    }
    let at = p.pos
    let n = string_literal(p)
    return -1 if (p.failed)
    var prefix = 0
    for (t in range(at, p.pos)) {
        prefix = max(prefix, literal_prefix(p, t))
    }
    if (prefix != 0) {
        stop(p, "cannot use {prefix == 4 ? "wide" : "unicode"} string literal in 'asm'")
        return -1
    }
    return n
}

//! a declarator's tail after it in a declaration at `place`: a GNU asm label `__asm__("name")` - none in an
//! old-style declaration list, where clang wants the `;` at it - then attributes; `before` holds the attributes
//! written before the declarator
def private init_declarator(var p : CParser; d, before : int; place : CPlace) : int {
    var asm_name = -1
    if (kind(p) == int(CTok.ASM) && place != CPlace.OLD_STYLE) {
        let at = p.pos
        p.pos++
        take(p, CTok.LPAREN)
        let name = asm_literal(p)
        return -1 if (name < 0)
        take(p, CTok.RPAREN)
        asm_name = node(p, CNode.ASM_LABEL, at, 0, name)
    }
    var attrs = CList()
    c_append(p.ast, attrs, before)
    c_append(p.ast, attrs, attributes(p))
    let n = node(p, CNode.INIT_DECL, start_of(p, d), 0, d, -1, asm_name)
    p.ast.nodes[n].d = attrs.head
    return n
}

//! clang's error at a parameter whose specifiers are attributes only and whose declarator is empty
let MISSING_PARAM = "expected parameter declarator"

//! clang's error at an old-style identifier list's first name outside a function definition (C11 6.7.6.3p3)
let PARAM_LIST_WITHOUT_TYPES = "a parameter list without types is only allowed in a function definition"

//! clang's error at the name of a declarator whose specifiers hold no type specifier (C99 6.7.2p2).
let IMPLICIT_INT = "type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"

//! A token of kind `k` after an identifier right after a member declaration's specifier list with no type
//! specifier makes the identifier a member's name, as clang reads it: a declarator's continuation or a width.
def continues_member(k : int) : bool => continues_declarator(k) || k == int(CTok.COLON)

//! A token of kind `k` after an identifier right after a specifier list with no type specifier makes the
//! identifier a declarator's name, as clang reads it; before any other token clang reads the identifier
//! as an unknown type name.
def continues_declarator(k : int) : bool {
    return (k == int(CTok.LBRACKET) || k == int(CTok.LPAREN) || k == int(CTok.SEMI) || k == int(CTok.COMMA) || k == int(CTok.ASSIGN)
        || k == int(CTok.ASM) || k == int(CTok.LBRACE) || k == int(CTok.RPAREN))
}

// the token after a declaration's specifier list starting at token `at` at `place`: an old-style declaration
// that declares nothing or holds a refused word is refused (`old_style_start_refused`); with no type specifier
// (`typed` false) the token is read as clang reads it: false past clang's error at a bad byte, at a block item's
// name its attributes alone come before (`attributed_name`), or at an identifier it takes as an unknown type name
def private untyped_start(var p : CParser; at : int; typed : bool; place : CPlace) : bool {
    if (place == CPlace.OLD_STYLE && (kind(p) == int(CTok.SEMI) || p.param_word > 0) && old_style_start_refused(p, at, typed)) {
        return false
    } elif (typed) {
        return true
    } elif (kind(p) == int(CTok.UNKNOWN) || (place == CPlace.BLOCK && kind(p) == int(CTok.IDENTIFIER) && attributed_name(p, at))) {
        stop(p, "expected identifier or '('")
        return false
    } elif (kind(p) == int(CTok.IDENTIFIER) && !continues_declarator(kind_at(p, 1))) {
        stop(p, "unknown type name '{c_spelling(p.unit, p.pos)}'")
        return false
    }
    return true
}

// a block item's specifier list from token `at` to the cursor is attributes alone, no `__extension__` before it, and
// the identifier at the cursor is bound as an ordinary name: clang reads the item as a statement the attributes
// cannot start and refuses the name
[cold_path]
def private attributed_name(p : CParser; at : int) : bool {
    return (at > 0 && p.unit.toks[at - 1].kind != int(CTok.EXTENSION) && past_attributes(p, at) == p.pos
        && c_binding(p, sym(p)) == CBinding.ORDINARY)
}

// true past clang's error after an old-style declaration's specifiers from token `at`, with no type specifier
// unless `typed`, when they end at a `;` or hold a refused word (`old_style_word`), in clang's order: a declaration
// of nothing, then an unknown type name or a bad byte where clang reads them first (left to `untyped_start`), a
// storage class or `_Thread_local` right after the specifiers, `inline` or `_Noreturn` once the first declarator
// and its attributes are read
[arch(at="ARCHITECTURE_PARSER.md#c-definitions"), cold_path]
def private old_style_start_refused(var p : CParser; at : int; typed : bool) : bool {
    if (kind(p) == int(CTok.SEMI)) {
        p.pos = at
        stop(p, "declaration does not declare a parameter")
        return true
    }
    let word = p.param_word
    p.param_word = 0
    let storage = p.unit.toks[word].kind <= int(CTok.THREAD_LOCAL)
    if (!typed && ((kind(p) == int(CTok.IDENTIFIER) && !continues_declarator(kind_at(p, 1))) || (kind(p) == int(CTok.UNKNOWN) && !storage))) {
        return false
    } elif (!storage) {
        declarator(p, CDeclarator.NAMED)
        attributes(p)
    }
    refuse_parameter_word(p, word)
    return true
}

// true past clang's implicit-int error at the name of declarator `d`, read with its asm label and attributes in
// a declaration whose specifiers hold no type specifier (`typed` false); the first function declarator at file
// scope whose next token it cannot take keeps the order of a typed one (`typed_order`)
def private implicit_int(var p : CParser; d : int; typed, file, first : bool) : bool {
    return false if (typed || p.failed || (file && first && typed_order(p, d)))
    let name_at = c_declarator_name_tok(p.ast, d)
    failure(p, name_at, "{c_where(p.unit, name_at)}: {IMPLICIT_INT}")
    p.pos = p.last
    return true
}

// true past clang's implicit-int error at member declarator `d`, whose declaration's specifiers hold no type
// specifier, read with its width and attributes: at its name, at the `:` from token `colon` of an unnamed bit-field
[cold_path]
def private untyped_member(var p : CParser; d, colon : int) : bool {
    return implicit_int(p, d, false, false, false) if (d >= 0)
    return false if (p.failed)
    failure(p, colon, "{c_where(p.unit, colon)}: {IMPLICIT_INT}")
    p.pos = p.last
    return true
}

// clang's error for a parameter from token `at` whose specifiers `specs` hold no type specifier and whose
// declarator is empty: at `at` when the specifiers are attributes only, else implicit int at the cursor
def private missing_parameter(var p : CParser; at, specs : int) {
    if (attributes_only(p.ast, specs)) {
        p.pos = at
        stop(p, MISSING_PARAM)
    } else {
        stop(p, IMPLICIT_INT)
    }
}

// the error at a prototype parameter's refused specifier word `t` (`c_parameter_word_with`), raised once its
// declarator is read unless the parse has failed before
[cold_path]
def private refuse_parameter_word(var p : CParser; t : int) {
    return if (p.failed)
    failure(p, t, "{c_where(p.unit, t)}: {c_parameter_word_text(p, t)}")
    p.pos = p.last
}

// true past clang's implicit-int error for a parameter whose specifiers hold no type specifier, read with its
// declarator `d` and attributes: at its name, or where an abstract declarator would hold one
def private untyped_parameter(var p : CParser; d : int) : bool {
    return false if (p.failed)
    let at = c_declarator_place(p.ast, d, p.pos)
    failure(p, at, "{c_where(p.unit, at)}: {IMPLICIT_INT}")
    p.pos = p.last
    return true
}

// true past clang's implicit-int error for a type name whose specifiers hold no type specifier, read through
// its abstract declarator `d` up to the `)` or `,` after it, where `d` would hold a name; false where a
// syntax error stands first at any other token
def private untyped_type_name(var p : CParser; d : int) : bool {
    let k = kind(p)
    return false if (p.failed || (k != int(CTok.RPAREN) && k != int(CTok.COMMA)))
    let at = c_declarator_place(p.ast, d, p.pos)
    failure(p, at, "{c_where(p.unit, at)}: {IMPLICIT_INT}")
    p.pos = p.last
    return true
}

// file-scope declarator `d` is a function declarator the cursor's token cannot follow, which clang reports
// before the missing type specifier, as for a typed one: not `;`, `,`, `=`, an asm label, an attribute,
// `{` or an old-style declaration list
def private typed_order(p : CParser; d : int) : bool {
    let f = c_name_function(p.ast, d)
    return false if (f < 0)
    let k = kind(p)
    return false if (k == int(CTok.SEMI) || k == int(CTok.COMMA) || k == int(CTok.ASSIGN) || k == int(CTok.ASM) || k == int(CTok.ATTRIBUTE) || k == int(CTok.LBRACE))
    return identifier_list_in(p.ast, d) != f
}

//! Where a declaration stands, which decides what it may be: at file scope a function definition,
//! a declaration of attributes alone and a `;` alone too; in a block; or in an old-style
//! definition's declaration list, where it types names of the identifier list.
enum CPlace {
    FILE
    BLOCK
    OLD_STYLE
    FOR_INIT    //!< a block's declaration as the first clause of a `for`
}

//! clang's error at a bad byte where a `for`'s clause wants its `;`
let FOR_SEMI = "expected ';' in 'for' statement specifier"

let private FN_BODY = "expected function body after function declarator"

//! the specifier list `specs` holds attributes only
def attributes_only(ast : CAst; specs : int) : bool {
    var at = specs
    while (at >= 0) {
        return false if (ast.nodes[at].kind != CNode.ATTRIBUTE)
        at = ast.nodes[at].next
    }
    return true
}

//! the first declarator `d` and its init-declarator `id` at file scope start a function definition:
//! `d` declares a function whose own declarator holds the only identifier list, `id` has no asm
//! label, the specifiers no `typedef`, and a body follows, or a declaration list after an
//! identifier list - never a prefix's end, which stands for the `;`; or `d` declares a function with no asm label and a bad byte follows, where clang
//! wants a body
[arch(at="ARCHITECTURE_PARSER.md#c-definitions")]
def private starts_definition(p : CParser; d, id, f : int; binding : CBinding) : bool {
    return false if (p.failed || f < 0 || p.ast.nodes[id].c >= 0)
    return true if (kind(p) == int(CTok.UNKNOWN))
    return false if (binding != CBinding.ORDINARY)
    let ids = identifier_list_in(p.ast, d)
    return false if (ids >= 0 && ids != f)
    let k = kind(p)
    return k == int(CTok.LBRACE) || (ids == f && k != int(CTok.SEMI) && k != int(CTok.COMMA) && k != int(CTok.ASSIGN) && !closes_at_end(p, CTok.SEMI))
}

//! clang's error at an old-style identifier list in declarator `d`, anywhere but a definition's own
//! function declarator, which `starts_definition` takes first; true when it stopped
def private identifier_list_refused(var p : CParser; d : int) : bool {
    let ids = identifier_list_in(p.ast, d)
    return false if (ids < 0 || p.failed)
    p.pos = p.ast.nodes[p.ast.nodes[ids].b].tok
    stop(p, PARAM_LIST_WITHOUT_TYPES)
    return true
}

//! the name declarator `d` declares in an old-style definition's declaration list, typed by `d` in
//! the identifier list of function declarator `f`; an error at the name when the parameter scope binds it
//! already - a declaration before typed it, an enumerator of the list - or the list does not hold it
[arch(at="ARCHITECTURE_PARSER.md#c-definitions")]
def private type_old_style_param(var p : CParser; f, d : int) {
    let name = name_node(p.ast, d)
    var param = p.ast.nodes[f].b
    while (param >= 0 && p.ast.nodes[param].a != p.ast.nodes[name].a) {
        param = p.ast.nodes[param].next
    }
    let bound = bound_here(p, p.ast.nodes[name].a)
    if (bound || param < 0 || p.ast.nodes[param].b >= 0) {
        p.pos = p.ast.nodes[name].tok
        fail(p, param < 0 && !bound ? "a name of the identifier list" : "a parameter declared once")
        return
    }
    p.ast.nodes[param].b = d
}

//! Bind again in the innermost scope what the parameter list of function declarator `f` bound:
//! every name its prototype scope declared, the parameters and the enumerators of a parameter's
//! type; none for an old-style identifier list, whose names `c_old_style_rescope` binds. The scope
//! a definition's body is read in.
[arch(at="ARCHITECTURE_PARSER.md#c-definitions")]
def c_parameters_declare(var p : CParser; f : int) {
    let n = p.ast.nodes[f]
    for (at in range(max(n.c, 0), max(n.c, 0) + max(n.d, 0))) {
        let entry = p.prototype_bindings[at]
        if (entry.y == C_PROTOTYPE_ENUMERATOR) {
            c_declare_enumerator(p, entry.x)
        } else {
            let ordinary = entry.y == int(CBinding.ORDINARY)
            c_declare(p, entry.x, entry.y == int(CBinding.TYPEDEF) ? CBinding.TYPEDEF : ordinary ? CBinding.ORDINARY : CBinding.NONE, ordinary ? CScopeClass.AUTOMATIC : CScopeClass.OTHER)
        }
    }
}

//! a function definition after its first declarator, whose init-declarator is `id` and function
//! declarator `f`: the name bound in the scope around it, then a scope for the parameters, which an
//! old-style declaration list types, every name of the identifier list once, the scope then holding those names
//! alone (`c_old_style_rescope`); then the body, whose
//! outermost block is that scope - its mark lent to `compound`, which opens and closes it. A bad
//! byte or `__extension__`, which no declaration specifier list starts with, ends the list where
//! clang wants the body - as its first token before the name is bound
[arch(at="ARCHITECTURE_PARSER.md#c-definitions")]
def private definition(var p : CParser; at, extension, specs, id, f : int) : int {
    let first = kind(p)
    if (first == int(CTok.UNKNOWN)) {
        stop(p, FN_BODY)
        return -1
    } elif (first == int(CTok.EXTENSION)) {
        stop(p, FN_BODY)
        p.pos = p.last
        p.body_at = p.pos
        return -1
    }
    let old_style = p.ast.nodes[f].op == 2
    let fname = c_declarator_name(p.ast, p.ast.nodes[id].a)
    if (old_style) {
        c_old_style_bind(p, fname)
    } elif (p.failed) {
        p.pos = p.last
        return -1
    } else {
        let clash = declare_checked(p, fname, CBinding.ORDINARY, CScopeClass.OTHER, true)
        if (clash) {
            let refusal = c_redefinition(p, fname, CBinding.ORDINARY, false)
            redefined(p, p.ast.nodes[id].a, refusal)
            return -1
        }
    }
    var param = old_style ? -1 : p.ast.nodes[f].b
    while (param >= 0) {
        array_context(p, p.ast.nodes[param].b, true, false, true)
        param = p.ast.nodes[param].next
    }
    c_scope_open(p)
    var old = CList()
    if (old_style) {
        while (!p.failed && kind(p) != int(CTok.LBRACE) && kind(p) != int(CTok.UNKNOWN) && kind(p) != int(CTok.EXTENSION)) {
            c_append(p.ast, old, declaration(p, CPlace.OLD_STYLE, f))
        }
        let ended = kind(p) == int(CTok.UNKNOWN) || kind(p) == int(CTok.EXTENSION)
        var listed = p.ast.nodes[f].b
        var untyped = -1
        while (listed >= 0) {
            untyped = p.ast.nodes[listed].b < 0 ? listed : untyped
            listed = p.ast.nodes[listed].next
        }
        if (!p.failed && untyped >= 0) {
            let name = c_symbol_text(p.unit, p.ast.nodes[untyped].a)
            p.pos = p.ast.nodes[untyped].tok
            stop(p, "parameter '{name}' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int")
        }
        if (!p.failed && ended) {
            stop(p, FN_BODY)
        }
        if (!p.failed) {
            let clash = c_old_style_redefinition(p, fname)
            redefined(p, p.ast.nodes[id].a, clash)
        }
        if (p.failed) {
            p.pos = p.last
        } else {
            c_old_style_rescope(p, f)
        }
    }
    c_parameters_declare(p, f)
    p.body_at = p.pos
    let mark = p.scopes.marks[length(p.scopes.marks) - 1]
    p.scopes.marks |> pop()
    let text = p.failed ? -1 : compound(p)
    p.scopes.marks |> push(mark)
    c_scope_close(p)
    let n = node(p, CNode.FUNC_DEF, at, extension, specs, id, old.head)
    p.ast.nodes[n].d = text
    return n
}

//! the `;` ending a declaration where `place` says, clang's text for a missing one by the place
def private declaration_end(var p : CParser; place : CPlace) {
    if (place == CPlace.FOR_INIT) {
        take(p, CTok.SEMI, FOR_SEMI)
        return
    }
    take_semi(p, place == CPlace.FILE ? "after top level declarator" : "at end of declaration")
}

//! a file-scope asm at the cursor refused, as Dumper A fails it closed, once it is read to its `;`
//! as clang reads it, so clang's errors in it come first: a qualifier, a bad byte, a wide or Unicode
//! literal
def private file_scope_asm(var p : CParser) {
    let at = p.pos
    p.pos++
    let k = kind(p)
    if (k == int(CTok.VOLATILE) || k == int(CTok.INLINE) || k == int(CTok.GOTO)) {
        stop(p, "meaningless '{c_spelling(p.unit, p.pos)}' on asm outside function")
        return
    }
    take(p, CTok.LPAREN, "expected '(' after 'asm'")
    if (!p.failed) {
        asm_literal(p)
    }
    take(p, CTok.RPAREN)
    take_semi(p, "after top-level asm block")
    if (!p.failed) {
        p.pos = at
        refuse(p, "a file-scope asm")
    }
}

//! a declaration at the cursor where `place` says, and its `;`, or a function definition at file
//! scope; `f` is the function declarator of an old-style declaration list
[arch(at="ARCHITECTURE_PARSER.md#c-declarations")]
def private declaration(var p : CParser; place : CPlace; f : int) : int {  // nolint:STYLE037 - its checks run inline at each declarator; a split is a call per declarator on the success path
    let at = p.pos
    var extension = 0
    while (accept(p, CTok.EXTENSION)) {
        extension = 1
    }
    let k = kind(p)
    if (k == int(CTok.STATIC_ASSERT) && place != CPlace.OLD_STYLE) {
        return static_assert_decl(p)
    } elif (k == int(CTok.ASM) && place == CPlace.FILE) {
        file_scope_asm(p)
        return -1
    } elif (k == int(CTok.SEMI) && place == CPlace.FILE) {
        p.pos++
        return -1
    }
    let specs_at = p.pos
    var typed = false
    let specs = specifiers(p, place == CPlace.OLD_STYLE ? CSpecifiers.OLD_STYLE : CSpecifiers.DECLARATION, typed)
    if (specs < 0) {
        fail(p, "a declaration", "expected identifier or '('")
        return -1
    } elif ((!typed || place == CPlace.OLD_STYLE) && !untyped_start(p, specs_at, typed, place)) {
        return -1
    }
    let storage = storage_set(p, specs)
    let binding = (storage & 1) != 0 ? CBinding.TYPEDEF : CBinding.ORDINARY
    var list = CList()
    var first = true
    var more = kind(p) != int(CTok.SEMI) && !closes_at_end(p, CTok.SEMI)
    while (!p.failed && more) {
        let before = first ? -1 : attributes(p)
        let d = declarator(p, CDeclarator.NAMED)
        array_context(p, d, place == CPlace.OLD_STYLE, false)
        let id = init_declarator(p, d, before, place)
        break if (!typed && implicit_int(p, d, typed, place == CPlace.FILE, first))
        let name_function = c_name_function(p.ast, d)
        if (first && starts_definition(p, d, id, name_function, binding)) {
            if (place == CPlace.FILE) {
                return definition(p, at, extension, specs, id, name_function)
            } elif (kind(p) == int(CTok.LBRACE)) {
                refuse(p, "a nested function definition")
                break
            }
        }
        if (identifier_list_refused(p, d) || p.failed) {
            break
        } elif (place != CPlace.OLD_STYLE) {
            let facts = name_function >= 0 ? C_SPEC_FUNCTION : (storage & C_SPEC_FACTS) != 0 ? c_type_facts(p.ast, d, storage) : 0
            let cls = c_declaration_class(p, storage, facts)
            let clash = declare_checked(p, c_declarator_name(p.ast, d), binding, cls, facts == C_SPEC_FUNCTION)
            if (clash) {
                redefined(p, d, c_redefinition(p, c_declarator_name(p.ast, d), binding, false, cls))
                break
            }
        } else {
            type_old_style_param(p, f, d)
            c_declare(p, c_declarator_name(p.ast, d), binding)
        }
        first = false
        if (binding == CBinding.ORDINARY && place != CPlace.OLD_STYLE && accept(p, CTok.ASSIGN)) {
            let value = kind(p) == int(CTok.LBRACE) ? init_list(p) : c_assignment(p)
            if (id >= 0) {
                p.ast.nodes[id].b = value
            }
        }
        c_append(p.ast, list, id)
        more = accept(p, CTok.COMMA) && !closes_at_end(p, CTok.SEMI)
    }
    declaration_end(p, place)
    return node(p, CNode.DECL, at, extension, specs, list.head)
}

//! A declaration in a block at the cursor and its `;` (C11 6.7): `__extension__`s, specifiers, then
//! init-declarators, each name bound in the innermost scope right after its declarator - as a
//! typedef name under `typedef`, else as an ordinary identifier - so its own initializer sees it.
//! A `_Static_assert` is a declaration too. A function definition has no place here, and an
//! identifier list outside one is clang's error.
def c_declaration(var p : CParser) : int => declaration(p, CPlace.BLOCK, -1)

//! the annotation of a pragma at the cursor (`CAnnot`), `none` for any other token
def private annot(p : CParser) : CAnnot => kind(p) == int(CTok.UNKNOWN) ? p.unit.toks[p.pos].annot : CAnnot.none

//! Where clang's parser takes a floating-point pragma's annotation: nowhere, at file scope, at a
//! compound statement's start.
enum private CFpPlace {
    none
    file
    compound
}

//! the pragma annotations at the cursor clang's parser takes here passed by: a pack's, a floating-point
//! one's at `fp` (file scope and a compound statement's start), acted on (`fp_act`), an `align=` one's when `align` (any
//! place but declaration specifiers), a `ms_struct` one's when `ms` (file scope, a compound
//! statement's start, a statement's place); true when one was
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-annotations")]
def private pass_pragmas(var p : CParser; fp : CFpPlace; align, ms : bool) : bool {
    let at = p.pos
    while (annot(p) == CAnnot.pack || (fp != CFpPlace.none && annot(p) == CAnnot.fp) || (align && annot(p) == CAnnot.align) || (ms && annot(p) == CAnnot.ms_struct)) {
        if (annot(p) == CAnnot.fp) {
            fp_act(p, fp == CFpPlace.file)
            break if (p.failed)
        }
        p.pos++
    }
    return p.pos != at
}

//! the floating-point pragma whose annotation is at the cursor acted on as clang's Sema acts on it, at
//! file scope when `file`: the options it sets into `p.fp`, `float_control`'s stack pushed or popped, or
//! clang's error where the options in force or the place forbid it
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp-state")]
def private fp_act(var p : CParser; file : bool) {
    let entry = p.unit.toks[p.pos].annot_pragma
    let fp = p.unit.pp.pragmas[entry].fp
    p.fp_state = -1
    if (fp.control != PpFloatControl.none) {
        float_control_act(p, fp, file)
    } elif (p.unit.pp.pragmas[entry].head == "STDC") {
        stdc_act(p, fp)
    } else {
        clang_fp_act(p, fp)
    }
}

// whether options `o` are precise (clang's `isPreciseFPEnabled`): none of the value-changing ones `float_control(precise, off)` sets
def private fp_precise(o : CFpOptions) : bool => !o.reassociate && !o.no_signed_zeros && !o.reciprocal && !o.approx_func

// `float_control(precise, on|off)` into `o`, contraction on or fast with it
def private set_fp_precise(var o : CFpOptions; on : bool) {
    o.reassociate = !on
    o.reciprocal = !on
    o.no_signed_zeros = !on
    o.no_nans = !on
    o.no_infs = !on
    o.approx_func = !on
    o.contract = on ? PpFpContract.on : PpFpContract.fast
}

// `#pragma float_control` acted on, at file scope when `file`
def private float_control_act(var p : CParser; fp : PpFpPragma; file : bool) {
    let push = fp.control == PpFloatControl.push || fp.control_push
    if ((push || fp.control == PpFloatControl.pop) && !file) {
        stop(p, "'#pragma float_control push/pop' can only appear at file or namespace scope or within a language linkage specification")
        return
    } elif (fp.control == PpFloatControl.precise && !fp.control_on && c_fp_exceptions(p.fp) == PpFpExceptions.strict) {
        stop(p, "'#pragma float_control(precise, off)' is illegal when except is enabled")
        return
    } elif (fp.control == PpFloatControl.precise && !fp.control_on && p.fp.fenv_access) {
        stop(p, "'#pragma float_control(precise, off)' is illegal when fenv_access is enabled")
        return
    } elif (fp.control == PpFloatControl.except && fp.control_on && !fp_precise(p.fp)) {
        stop(p, "'#pragma float_control(except, on)' is illegal when precise is disabled")
        return
    }
    if (push) {
        p.fp_pushed |> push(p.fp)
    }
    if (fp.control == PpFloatControl.precise) {
        set_fp_precise(p.fp, fp.control_on)
    } elif (fp.control == PpFloatControl.except) {
        p.fp.exceptions = fp.control_on ? PpFpExceptions.strict : PpFpExceptions.ignore
    } elif (fp.control == PpFloatControl.pop && !empty(p.fp_pushed)) {
        p.fp = p.fp_pushed[length(p.fp_pushed) - 1]
        p.fp_pushed |> pop()
    }
}

// a `#pragma STDC` switch or `FENV_ROUND` acted on
def private stdc_act(var p : CParser; fp : PpFpPragma) {
    if (fp.fenv_access == PpFpSwitch.on && !fp_precise(p.fp)) {
        stop(p, "'#pragma STDC FENV_ACCESS ON' is illegal when precise is disabled")
        return
    }
    if (fp.contract != PpFpContract.unset) {
        p.fp.contract = fp.contract
    }
    if (fp.fenv_access != PpFpSwitch.unset) {
        p.fp.fenv_access = fp.fenv_access == PpFpSwitch.on
    }
    if (fp.cx_limited_range != PpFpSwitch.unset) {
        p.fp.cx_limited_range = fp.cx_limited_range == PpFpSwitch.on
    }
    if (fp.round != PpFpRound.unset) {
        p.fp.round = fp.round
    }
}

// a `#pragma clang fp` acted on, its options in the order clang's parser hands them to Sema: reassociate,
// reciprocal, contract, exceptions, eval_method
def private clang_fp_act(var p : CParser; fp : PpFpPragma) {
    if (p.fp_eval_set && (fp.reassociate == PpFpSwitch.on || fp.reciprocal == PpFpSwitch.on)) {
        let option = fp.reassociate == PpFpSwitch.on ? "reassociate" : "reciprocal"
        stop(p, "'#pragma clang fp eval_method' cannot be used with '#pragma clang fp {option}'")
        return
    }
    if (fp.reassociate != PpFpSwitch.unset) {
        p.fp.reassociate = fp.reassociate == PpFpSwitch.on
    }
    if (fp.reciprocal != PpFpSwitch.unset) {
        p.fp.reciprocal = fp.reciprocal == PpFpSwitch.on
    }
    if (fp.contract != PpFpContract.unset) {
        p.fp.contract = fp.contract
    }
    if (fp.exceptions != PpFpExceptions.unset) {
        p.fp.exceptions = fp.exceptions
    }
    if (fp.eval_method != PpFpEval.unset) {
        p.fp.eval_method = fp.eval_method
        p.fp_eval_set = true
    }
}

//! the options in force at token `tok`, a compound statement's `{` (past its leading pragmas) or an
//! external declaration's first token, kept for the builder (`c_fp_at`)
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp-state")]
def private fp_mark(var p : CParser; tok : int) {
    if (p.fp_state < 0) {
        p.fp_states |> push(p.fp)
        p.fp_state = length(p.fp_states) - 1
    }
    if (p.fp_state != 0) {
        p.fp_at[tok] = p.fp_state
    }
}

//! a floating-point pragma's annotation at the cursor, which clang's parser takes only at file scope or a
//! compound statement's start, refused with clang's text
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-annotations")]
def private misplaced_pragma(var p : CParser) {
    let entry = p.unit.toks[p.pos].annot_pragma
    let text = p.unit.pp.pragmas[entry].text
    let rest = slice(text, find(text, " ") + 1)
    let word = find(rest, " ") < 0 ? rest : slice(rest, 0, find(rest, " "))
    let head = p.unit.pp.pragmas[entry].head
    let name = head == "float_control" ? head : head != "STDC" ? "clang fp" : word == "FP_CONTRACT" ? "fp_contract" : "STDC {word}"
    stop(p, "'#pragma {name}' can only appear at file scope or at the start of a compound statement")
}

//! the pragma annotations at a statement's place passed by as clang's parser takes them there: a
//! pack's, a loop hint's before a loop (`loop_hints`), a floating-point one's refused (`misplaced_pragma`); true
//! when one was passed
def private statement_pragmas(var p : CParser) : bool {
    let passed = pass_pragmas(p, CFpPlace.none, true, true)
    if (annot(p) == CAnnot.fp) {
        misplaced_pragma(p)
    } elif (annot(p) == CAnnot.loop) {
        loop_hints(p)
        return true
    }
    return passed
}

// clang's error `what` at column `col` of the line of annotation token `t`
def private stop_at_hint(var p : CParser; t, col : int; what : string) {
    if (!p.failed) {
        failure(p, t, "{c_hint_place(p, t, col)}: {what}")
    }
    p.pos = p.last
}

//! the loop hints at the cursor, at a statement's place, passed by as clang's parser takes them: each
//! one's operand error first, each count it hands on read as a constant expression to its end (a token
//! the expression leaves before it clang's warning, passed by), then `expected statement` before a `}`,
//! clang's error for a statement that is no `for`, `while` or `do`, and their options' check
//! (`c_loop_hint_conflict`) - by the builder once it has the counts' values when a count is an expression
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-loop-hints")]
def private loop_hints(var p : CParser) {
    let first = p.pos
    var counted = false
    while (annot(p) == CAnnot.loop) {
        let pr & = unsafe(p.unit.pp.pragmas[p.unit.toks[p.pos].annot_pragma])
        if (!empty(pr.hint_error)) {
            stop_at_hint(p, p.pos, pr.hint_error_col, pr.hint_error)
            return
        }
        p.pos++
        for (j in range(pr.hint_first, pr.hint_first + pr.hint_count)) {
            continue if (p.unit.pp.loop_options[j].expr_first < 0)
            let n = c_constant_expression(p)
            return if (p.failed)
            while (annot(p) != CAnnot.hint_end && kind(p) != int(CTok.EOF)) {
                p.pos++
            }
            if (kind(p) == int(CTok.EOF)) {
                fail(p, "the end of a loop hint's count")
                return
            }
            p.pos++
            p.hint_values[j] = n
            counted = true
        }
    }
    let last = p.pos
    if (kind(p) == int(CTok.RBRACE)) {
        stop(p, "expected statement")
        return
    } elif (kind(p) != int(CTok.FOR) && kind(p) != int(CTok.WHILE) && kind(p) != int(CTok.DO)) {
        let name = p.unit.pp.pragmas[p.unit.toks[first].annot_pragma].hint
        stop(p, "expected a for, while, or do-while loop to follow '#pragma {name}'")
        return
    } elif (counted) {
        p.hinted_loops[p.pos] = int2(first, last)
        return
    }
    var opts : array<CLoopHintOption>
    opts |> reserve(last - first)
    for (t in range(first, last)) {
        continue if (annot_at(p, t) != CAnnot.loop)
        let pr = p.unit.pp.pragmas[p.unit.toks[t].annot_pragma]
        for (j in range(pr.hint_first, pr.hint_first + pr.hint_count)) {
            opts |> push(CLoopHintOption(annot = t, option = p.unit.pp.loop_options[j]))
        }
    }
    let conflict = c_loop_hint_conflict(opts)
    if (!empty(conflict.text)) {
        p.hint_conflicts[p.pos] = conflict
    }
}

//! the statement at the cursor with no label; a loop whose hints' options disagree then raises their
//! check's error, as clang's Sema checks the hints once the loop is read
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-loop-hints")]
def private loop_checked(var p : CParser) : int {
    let at = p.pos
    let n = unlabeled(p)
    if (!p.failed && !p.prefix && key_exists(p.hint_conflicts, at)) {
        let conflict = p.hint_conflicts?[at] ?? (annot = 0, col = 0, text = "")
        let top = length(p.items) - 1
        if (top >= 0 && p.items[top] == at) {
            p.items[top] = p.pos
        }
        stop_at_hint(p, conflict.annot, conflict.col, conflict.text)
    }
    return n
}

// the annotation token `t` is, `none` for any other token
def private annot_at(p : CParser; t : int) : CAnnot => p.unit.toks[t].kind == int(CTok.UNKNOWN) ? p.unit.toks[t].annot : CAnnot.none

//! One option of the loop hints before a loop, as their check reads it: its hint's annotation token
//! and the option, a count's state taken from its value.
struct CLoopHintOption {
    annot : int
    option : PpLoopOption = PpLoopOption()
}

//! clang's check of the options of the hints before one loop, in order: a second state or count of
//! one category a duplicate, a count with a `disable` (or any unroll state) incompatible - the error
//! text, at column `col` of annotation token `annot`; "" when they agree
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-loop-hints")]
def c_loop_hint_conflict(opts : array<CLoopHintOption>) : tuple<annot : int; col : int; text : string> {
    var states, counts : table<string; PpLoopOption>
    for (h in opts) {
        let o = h.option
        let prev = o.numeric ? counts?[o.category] ?? PpLoopOption() : states?[o.category] ?? PpLoopOption()
        if (o.numeric) {
            counts[o.category] = o
        } else {
            states[o.category] = o
        }
        if (!empty(prev.shown)) {
            return (annot = h.annot, col = o.col, text = "duplicate directives '{prev.shown}' and '{o.shown}'")
        }
        let state = states?[o.category] ?? PpLoopOption()
        let count = counts?[o.category] ?? PpLoopOption()
        if (!empty(state.shown) && !empty(count.shown) && (o.category == "unroll" || o.category == "unroll_and_jam" || state.disable)) {
            return (annot = h.annot, col = o.col, text = "incompatible directives '{state.shown}' and '{count.shown}'")
        }
    }
    return (annot = -1, col = 0, text = "")
}

//! `file:line:col` of column `col` of the line of annotation token `t`, where clang's parser places a
//! loop hint's errors.
def c_hint_place(p : CParser; t, col : int) : string {
    let tok = p.unit.toks[t]
    return "{c_file_name(p.unit, tok.file)}:{tok.line}:{col}"
}

//! The unit at the cursor to its end (C11 6.9): its external declarations, function definitions
//! among them, as the list of a `unit` node. A `;` alone declares nothing and makes no node; a
//! file-scope asm is refused.
[arch(at="ARCHITECTURE_PARSER.md#c-definitions")]
def c_unit(var p : CParser) : int {
    p.read_by_lr = false
    let at = p.pos
    var list = CList()
    while (!p.failed && kind(p) != int(CTok.EOF)) {
        p.decl_start = p.pos
        continue if (pass_pragmas(p, CFpPlace.file, true, true))
        fp_mark(p, p.pos)
        c_append(p.ast, list, declaration(p, CPlace.FILE, -1))
    }
    raise_refusal(p)
    return node(p, CNode.UNIT, at, 0, list.head)
}

//! the token at `t` and those after it start a declaration in a block, past any `__extension__`s:
//! a storage class, a function specifier, `_Static_assert`, or a type name's first token, but an
//! identifier followed by `:`, which is a label, and attributes followed by `;`, a null statement
//! unless an `__extension__` before them makes a declaration of attributes alone, as clang takes it
[arch(at="ARCHITECTURE_STATEMENTS.md#c-statements")]
def private declaration_starts(p : CParser) : bool {
    var t = p.pos
    while (p.unit.toks[t].kind == int(CTok.EXTENSION)) {
        t++
    }
    let k = p.unit.toks[t].kind
    if (k == int(CTok.ATTRIBUTE)) {
        return p.unit.toks[past_attributes(p, t)].kind != int(CTok.SEMI) || p.unit.toks[p.pos].kind == int(CTok.EXTENSION)
    }
    return ((k >= int(CTok.TYPEDEF) && k <= int(CTok.NORETURN)) || k == int(CTok.STATIC_ASSERT)
        || (type_starts_at(p, t) && !(k == int(CTok.IDENTIFIER) && p.unit.toks[min(t + 1, p.last)].kind == int(CTok.COLON))))
}

// the token past the `__attribute__((...))`s from token `t`
def private past_attributes(p : CParser; t : int) : int {
    var at = t
    while (at < p.last && p.unit.toks[at].kind == int(CTok.ATTRIBUTE)) {
        at++
        var depth = 0
        while (at < p.last) {
            let a = p.unit.toks[at].kind
            at++
            depth += a == int(CTok.LPAREN) ? 1 : a == int(CTok.RPAREN) ? -1 : 0
            break if (depth == 0)
        }
    }
    return at
}

//! a compound statement at its `{` (C11 6.8.2): a scope and a nesting level, declarations and
//! statements in any order, to its `}`
[arch(at="ARCHITECTURE_STATEMENTS.md#c-statements")]
def private compound(var p : CParser) : int {
    let at = p.pos
    return -1 if (!enter(p))
    p.pos++
    let outer_fp = p.fp
    let outer_state = p.fp_state
    let outer_eval = p.fp_eval_set
    pass_pragmas(p, CFpPlace.compound, true, true)
    fp_mark(p, at)
    c_scope_open(p)
    var items = CList()
    let body = p.body_at >= 0
    let top = length(p.items)
    if (body) {
        p.items |> push(p.pos)
    }
    while (!p.failed && kind(p) != int(CTok.RBRACE) && kind(p) != int(CTok.EOF)) {
        if (body) {
            p.items[top] = p.pos
        }
        continue if (statement_pragmas(p) || p.failed)
        c_append(p.ast, items, declaration_starts(p) ? declaration(p, CPlace.BLOCK, -1) : statement(p, true))
    }
    if (body) {
        p.items[top] = p.pos
    }
    take(p, CTok.RBRACE)
    if (body) {
        p.items |> resize(top)
    }
    if (at == p.body_at) {
        p.body_at = -1
    }
    p.fp = outer_fp
    p.fp_state = outer_state
    p.fp_eval_set = outer_eval
    c_scope_close(p)
    leave(p)
    return node(p, CNode.COMPOUND, at, 0, items.head)
}

//! a statement that is the body of a selection or iteration statement: a scope and a nesting level
//! of its own (C11 6.8.4p3, 6.8.5p5)
def private secondary(var p : CParser) : int {
    return -1 if (!enter(p))
    c_scope_open(p)
    let s = c_statement(p)
    c_scope_close(p)
    leave(p)
    return s
}

//! the label at the cursor with no statement yet: `name:` and the attributes after it, `case` with
//! a GNU range's last value, or `default`; -1 when no label stands there
def private label_at(var p : CParser) : int {
    let at = p.pos
    let k = kind(p)
    if (k == int(CTok.IDENTIFIER) && kind_at(p, 1) == int(CTok.COLON)) {
        p.pos += 2
        let n = node(p, CNode.LABEL, at, 0, p.unit.toks[at].sym)
        p.ast.nodes[n].d = attributes(p)
        return n
    } elif (k == int(CTok.CASE)) {
        p.pos++
        let value = c_constant_expression(p)
        let last = accept(p, CTok.ELLIPSIS) ? c_constant_expression(p) : -1
        take_ending(p, CTok.COLON, "after 'case'")
        return node(p, CNode.CASE, at, 0, value, last)
    } elif (k == int(CTok.DEFAULT)) {
        p.pos++
        take_ending(p, CTok.COLON, "after 'default'")
        return node(p, CNode.DEFAULT, at)
    }
    return -1
}

//! label `n`'s statement set to `s`
def private label_statement(var p : CParser; n, s : int) {
    let kind = p.ast.nodes[n].kind
    if (kind == CNode.LABEL) {
        p.ast.nodes[n].b = s
    } elif (kind == CNode.CASE) {
        p.ast.nodes[n].c = s
    } else {
        p.ast.nodes[n].a = s
    }
}

//! A statement at the cursor (C11 6.8). A run of labels is read in a loop, each the statement of
//! the one before, so a long run costs no recursion.
def c_statement(var p : CParser) : int => statement(p, false)

//! a statement at the cursor, `in_block` when it is an item of a compound statement: only there may
//! a block's `}` or a declaration follow labels, as clang takes it
[arch(at="ARCHITECTURE_STATEMENTS.md#c-statements")]
def private statement(var p : CParser; in_block : bool) : int {
    var first = -1
    var last = -1
    var passed = statement_pragmas(p)
    while (!p.failed) {
        let n = label_at(p)
        break if (n < 0)
        passed = statement_pragmas(p)
        if (last >= 0) {
            label_statement(p, last, n)
        } else {
            first = n
        }
        last = n
    }
    return -1 if (p.failed)
    return loop_checked(p) if (last < 0)
    var s = -1
    if (!in_block) {
        s = loop_checked(p)
    } elif (passed && kind(p) == int(CTok.RBRACE)) {
        stop(p, "expected statement")
    } elif (kind(p) != int(CTok.RBRACE)) {
        s = declaration_starts(p) ? declaration(p, CPlace.BLOCK, -1) : loop_checked(p)
    }
    if (s >= 0) {
        label_statement(p, last, s)
    }
    if (!p.failed) {
        c_labels_end(p, first, last, s)
    }
    return first
}

//! `if`, then any chain of `else if`, read in a loop so a long chain costs no recursion; each `if`
//! a scope of its own
[arch(at="ARCHITECTURE_STATEMENTS.md#c-statements")]
def private if_statement(var p : CParser) : int {
    var first = -1
    var prev = -1
    var scopes = 0
    while (!p.failed) {
        let at = p.pos
        p.pos++
        c_scope_open(p)
        scopes++
        take(p, CTok.LPAREN)
        let condition = c_expression(p)
        take(p, CTok.RPAREN)
        let n = node(p, CNode.IF, at, 0, condition, secondary(p))
        if (prev >= 0) {
            p.ast.nodes[prev].c = n
        } else {
            first = n
        }
        prev = n
        break if (!accept(p, CTok.ELSE))
        if (kind(p) != int(CTok.IF)) {
            p.ast.nodes[n].c = secondary(p)
            break
        }
    }
    for (_ in range(scopes)) {
        c_scope_close(p)
    }
    // every `if` of an `else if` chain ends where the chain's last branch ends
    let branch = prev >= 0 && p.ast.nodes[prev].c >= 0 ? p.ast.nodes[prev].c : prev >= 0 ? p.ast.nodes[prev].b : -1
    let chain_end = end_of(p, branch)
    var link = first
    for (_ in range(scopes)) {
        break if (link < 0)
        p.ast.nodes[link].last = chain_end
        link = p.ast.nodes[link].c
    }
    return first
}

//! `switch` or `while`: a parenthesised expression and a statement, in a scope
def private switch_or_while(var p : CParser) : int {
    let at = p.pos
    let k = kind(p)
    p.pos++
    c_scope_open(p)
    take(p, CTok.LPAREN)
    let e = c_expression(p)
    take(p, CTok.RPAREN)
    let n = node(p, k == int(CTok.SWITCH) ? CNode.SWITCH : CNode.WHILE, at, 0, e, secondary(p))
    p.ast.nodes[n].last = end_of(p, p.ast.nodes[n].b)
    c_scope_close(p)
    return n
}

//! `do statement while (expression);`, in a scope
def private do_statement(var p : CParser) : int {
    let at = p.pos
    p.pos++
    c_scope_open(p)
    let body = secondary(p)
    if (p.prefix && kind(p) == int(CTok.EOF)) {
        c_scope_close(p)
        let n = node(p, CNode.FOR, at)
        p.ast.nodes[n].d = body
        return n
    }
    take(p, CTok.WHILE)
    take(p, CTok.LPAREN, "do/while")
    let e = c_expression(p)
    take(p, CTok.RPAREN)
    let close = p.pos - 1
    take_semi(p, "after do/while statement")
    c_scope_close(p)
    let n = node(p, CNode.DO, at, 0, body, e)
    p.ast.nodes[n].last = close
    return n
}

//! `for`: a declaration or an expression, a condition, a step, each optional, and a statement; the
//! declaration's names in a scope that ends with the statement (C11 6.8.5p5)
[arch(at="ARCHITECTURE_STATEMENTS.md#c-statements")]
def private for_statement(var p : CParser) : int {
    let at = p.pos
    p.pos++
    c_scope_open(p)
    take(p, CTok.LPAREN)
    var init = -1
    if (!p.failed && declaration_starts(p)) {
        init = declaration(p, CPlace.FOR_INIT, -1)
    } elif (!accept(p, CTok.SEMI)) {
        init = c_expression(p)
        take(p, CTok.SEMI, FOR_SEMI)
    }
    let condition = kind(p) == int(CTok.SEMI) || closes_at_end(p, CTok.SEMI) ? -1 : c_expression(p)
    take(p, CTok.SEMI, FOR_SEMI)
    let step = kind(p) == int(CTok.RPAREN) || closes_at_end(p, CTok.RPAREN) ? -1 : c_expression(p)
    take(p, CTok.RPAREN)
    let n = node(p, CNode.FOR, at, 0, init, condition, step)
    p.ast.nodes[n].d = secondary(p)
    p.ast.nodes[n].last = end_of(p, p.ast.nodes[n].d)
    c_scope_close(p)
    return n
}

//! the operands of one asm section: each an optional `[name]`, its constraint and its expression in
//! parentheses, read as an expression so a declaration in it binds as clang binds it; a clobber
//! section's are string literals
[arch(at="ARCHITECTURE_STATEMENTS.md#c-statements")]
def private asm_operands(var p : CParser; clobbers : bool) : int {
    var list = CList()
    if (kind(p) == int(CTok.COLON) || kind(p) == int(CTok.RPAREN)) {
        return list.head
    }
    while (!p.failed) {
        let at = p.pos
        if (clobbers && list.head < 0 && (kind(p) == int(CTok.UNKNOWN) || kind(p) == int(CTok.EOF))) {
            break if (closes_at_end(p, CTok.RPAREN))
            stop(p, "expected ')'")
        } elif (clobbers) {
            c_append(p.ast, list, asm_literal(p))
        } else {
            var name = -1
            if (accept(p, CTok.LBRACKET)) {
                if (kind(p) != int(CTok.IDENTIFIER)) {
                    fail(p, "an asm operand name", "expected identifier")
                    break
                }
                name = sym(p)
                p.pos++
                take(p, CTok.RBRACKET)
            }
            let constraint = p.failed ? -1 : asm_literal(p)
            take(p, CTok.LPAREN, "expected '(' after 'asm operand'")
            let e = p.failed ? -1 : c_expression(p)
            take(p, CTok.RPAREN)
            c_append(p.ast, list, node(p, CNode.ASM_OPERAND, at, 0, name, constraint, e))
        }
        break if (!accept(p, CTok.COMMA))
    }
    return list.head
}

//! an asm statement: `volatile`, `inline` and `goto` once each, the template, then up to three
//! sections of operands, outputs, inputs and clobbers, and `asm goto`'s labels after a fourth `:`;
//! `asm goto` is read whole, then refused (`refuse_later`)
[arch(at="ARCHITECTURE_STATEMENTS.md#c-statements")]
def private asm_statement(var p : CParser) : int {
    let at = p.pos
    p.pos++
    var flags = 0
    var goto_at = -1
    while (!p.failed) {
        let k = kind(p)
        let bit = k == int(CTok.VOLATILE) ? 1 : k == int(CTok.INLINE) ? 2 : k == int(CTok.GOTO) ? 4 : 0
        goto_at = bit == 4 && goto_at < 0 ? p.pos : goto_at
        if (bit == 0) {
            break
        } elif ((flags & bit) != 0) {
            stop(p, "duplicate asm qualifier '{bit == 1 ? "volatile" : bit == 2 ? "inline" : "goto"}'")
            break
        }
        flags |= bit
        p.pos++
    }
    take(p, CTok.LPAREN, "expected 'volatile', 'inline', 'goto', or '('")
    let n = node(p, CNode.ASM, at, flags & 3, p.failed ? -1 : asm_literal(p))
    var sections = 0
    if (accept(p, CTok.COLON)) {
        sections = 1
        p.ast.nodes[n].b = asm_operands(p, false)
        if (accept(p, CTok.COLON)) {
            sections = 2
            p.ast.nodes[n].c = asm_operands(p, false)
            if (accept(p, CTok.COLON)) {
                sections = 3
                p.ast.nodes[n].d = asm_operands(p, true)
            }
        }
    }
    if (goto_at >= 0 && sections > 0 && !p.failed) {
        asm_labels(p, sections)
    }
    take_plain(p, CTok.RPAREN)
    p.ast.nodes[n].last = p.failed ? p.ast.nodes[n].last : p.pos - 1
    take_semi(p, "after asm statement")
    if (goto_at >= 0) {
        refuse_later(p, goto_at, "asm goto")
    }
    return n
}

// `asm goto`'s labels: after the clobbers, `:` and identifiers separated by `,`; a section ended
// before it is clang's `expected ':'`
def private asm_labels(var p : CParser; sections : int) {
    if (sections < 3 || !accept(p, CTok.COLON)) {
        fail(p, "':'")
        return
    }
    while (!p.failed) {
        if (kind(p) != int(CTok.IDENTIFIER)) {
            fail(p, "identifier")
            return
        }
        p.pos++
        break if (!accept(p, CTok.COMMA))
    }
}

//! a statement with no label at the cursor
def private unlabeled(var p : CParser) : int {
    let at = p.pos
    let k = kind(p)
    if (k == int(CTok.LBRACE)) {
        return compound(p)
    } elif (k == int(CTok.IF)) {
        return if_statement(p)
    } elif (k == int(CTok.SWITCH) || k == int(CTok.WHILE)) {
        return switch_or_while(p)
    } elif (k == int(CTok.DO)) {
        return do_statement(p)
    } elif (k == int(CTok.FOR)) {
        return for_statement(p)
    } elif (k == int(CTok.ASM)) {
        return asm_statement(p)
    }
    return node(p, CNode.NULL_STMT, at) if (p.prefix && k == int(CTok.EOF))
    var n = -1
    if (k == int(CTok.GOTO)) {
        p.pos++
        if (kind(p) == int(CTok.STAR)) {
            let star = p.pos
            p.pos++
            c_expression(p)
            take_semi(p, "after goto statement")
            if (!p.failed) {
                p.pos = star
                refuse(p, "a computed goto (goto *)")
            }
            return -1
        } elif (kind(p) != int(CTok.IDENTIFIER)) {
            fail(p, "a label name", "expected identifier")
        } else {
            n = node(p, CNode.GOTO, at, 0, sym(p))
            p.pos++
            p.ast.nodes[n].last = p.pos - 1
        }
    } elif (k == int(CTok.CONTINUE) || k == int(CTok.BREAK)) {
        p.pos++
        n = node(p, k == int(CTok.CONTINUE) ? CNode.CONTINUE : CNode.BREAK, at)
    } elif (k == int(CTok.RETURN)) {
        p.pos++
        n = node(p, CNode.RETURN, at, 0, kind(p) == int(CTok.SEMI) ? -1 : c_expression(p))
    } elif (k == int(CTok.SEMI) || k == int(CTok.ATTRIBUTE)) {
        n = node(p, CNode.NULL_STMT, at)
        p.ast.nodes[n].d = attributes(p)
    } else {
        n = node(p, CNode.EXPR_STMT, at, 0, c_expression(p))
    }
    let statements = fixed_array((CTok.GOTO, "after goto statement"), (CTok.CONTINUE, "after continue statement"),
                                 (CTok.BREAK, "after break statement"), (CTok.RETURN, "after return statement"))
    var after = "after expression"
    for (named in statements) {
        after = int(named._0) == k ? named._1 : after
    }
    take_semi(p, after)
    if (n >= 0 && p.ast.nodes[n].kind == CNode.NULL_STMT) {
        p.ast.nodes[n].last = p.pos - 1
    }
    return n
}
