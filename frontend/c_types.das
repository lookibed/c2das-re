options gen2
options indenting = 4

module c_types public

require strings
require daslib/strings_boost
require daslib/fio
require c_parser public
require c_layout public
require ../converter/cir.das public
require ../converter/bit_units.das

//! What an identifier names where the walk stands: a variable or a function, its declared pool
//! type, the parameter types an old-style definition's calls convert to, and whether its
//! declaration has a prototype.
struct CId {
    t : int
    is_function : bool
    proto : bool
    old_style : int     //!< the pool function type an old-style definition's calls convert by, -1 for none
    builtin : bool      //!< a builtin function of `BUILTIN_FUNCTIONS`, referenced only as a callee
    name : string       //!< the name a reference to it spells in the C-IR (`ARCHITECTURE_NAMES.md`)
    enum_t : int = -1   //!< an enumerator: the pool enum type it belongs to; -1 for any other identifier
    enum_v : int64      //!< an enumerator's value
    automatic : bool    //!< a parameter or a block-scope object of automatic storage, whose address is no constant
    va_builtin : bool   //!< `__builtin_va_start`, `__builtin_va_end` or `__builtin_va_copy`: its lists passed whole under msvc, decayed under linux, `va_start`'s last argument as written
    custom : bool       //!< a builtin clang checks itself (`__builtin_signbit`, the overflow builtins): its arguments are only made values
    thread_local : bool //!< a `_Thread_local` object, whose address is no constant either
}

//! The table entry Dumper A writes for a record it holds opaque: its name, its one field and the
//! field's pool type, its size and alignment in bytes.
struct COpaque {
    name : string
    field : string
    field_t : int
    size : int
    align : int
}

//! The C-IR type table of one unit as Dumper A builds it (`ARCHITECTURE_TYPES.md`): every type a
//! declaration reaches, once, in the order Dumper A's walk first uses it, each `spell` as clang
//! spells it under the dialect. `pool` holds the types the builder has met, typedefs resolved, by
//! the same structural key, a qualified type apart from its unqualified one; `c_types_use` interns
//! a pool type into the table, qualifiers dropped, its parts first.
//! Beside it, what the walk over the unit keeps: the identifiers in scope, the return type of the
//! function being read, and the evaluator of an integer constant expression an array size spells
//! (`c_exprs.das`'s).
struct CTypes {
    tu : CirTu
    index : table<string; int>      //!< a table entry's key to its index
    pool : array<CirType>           //!< every type met, referring to other pool types
    pool_index : table<string; int> //!< a pool type's key to its index
    used : array<int>               //!< per pool type, its table index; -1 while no use reached it
    quals : array<int>              //!< per pool type, its own qualifiers (`C_CONST`, `C_VOLATILE`, `C_RESTRICT`)
    unqualified : array<int>        //!< per pool type, the pool type without its own qualifiers
    typedefs : table<int; int>      //!< a typedef name's symbol to the pool type it names
    untyped : table<int; string>    //!< a library typedef name the builder does not type, and why
    typedef_aligns : table<int; int2>   //!< a typedef name whose type an `aligned` typedef names to `c_typedef_alignment`'s answer for it
    undo : array<tuple<sym : int; was : int; was_aligns : int2>>   //!< the bindings a block's end restores
    marks : array<int>
    declared : table<int; bool>     //!< the function names declared so far
    library_dir : string            //!< the own libc headers' folder, whose declarations add no type
    old_style : array<int>          //!< the promoted parameter types an old-style definition's type takes
    ids : table<int; CId>           //!< an identifier's symbol to what it names where the walk stands
    id_undo : array<tuple<sym : int; had : bool; was : CId>>
    id_marks : array<int>
    ret : int                       //!< the pool result type of the function being read
    cases : table<int64; bool>      //!< the case values of the innermost switch read so far, converted to its type
    switch_t : int = -1             //!< the promoted pool type of the innermost switch's controlling expression
    no_address_refs : table<uint64; bool>   //!< per reference node built (by its address), whether it names an automatic or thread-local object
    case_ranges : array<int64[2]>   //!< the GNU case ranges of the innermost switch read so far, converted to its type
    fn_variadic : bool              //!< the function being read takes `...`
    library_results : table<int; int>   //!< a C library function the unit redeclares with another integer result, to the library's result type
    weak_names : table<int; int>    //!< a name a declaration marks `weak`, to the token of its first such declaration
    noreturn_lists : table<int>     //!< the attribute lists that may name `noreturn`: a function declaration's own, whose `noreturn` clang puts in that function's type
    noreturn_functions : table<string>  //!< the C-IR name of each function a declaration read so far gives the `noreturn` attribute
    defined_names : table<int; bool>    //!< a name the unit defines at file scope: a function with a body, an object not `extern` or with an initializer
    tu_prefix : string              //!< the unit's file stem as an identifier, a file static's prefix
    linkage_names : table<string; string>   //!< a name with internal linkage to its C-IR name
    external_names : table<string>          //!< a name declared with external linkage
    program_dir : string                    //!< the program root, `/` last; "" for none: every file but the own headers'
    in_program_of : table<int; bool>        //!< per file name of the unit, whether its declarations are the program's
    file_scope_names : table<string>        //!< every name declared at file scope or by a block-scope `extern` or prototype
    hoisted_names : table<string>           //!< the names of the statics hoisted so far
    fn_all_locals : table<string>           //!< the parameter and variable names of the function being read, renames included
    fn_extern_names : table<string>         //!< the names its block-scope `extern` declarations and prototypes declare
    fn_name : string                        //!< the C name of the function being read
    fold : function<(var b : CTypes; var p : CParser; n : int; var v : int64&) : bool> //!< an integer constant expression's value; null for none
    prior : table<int; int>         //!< an ordinary name declared at file scope, or `extern`, to its (composite) pool type
    prototyped : table<int; bool>   //!< such a name whose function type has a prototype
    library_functions : table<int; int2>    //!< a function the own headers declare: its declaration and init-declarator
    unit_items : int                //!< the unit's first external declaration
    fold_type : function<(var b : CTypes; var p : CParser; n : int; var v : int64&; var t : int&) : bool> //!< the same with the expression's pool type, unqualified; null for none
    tag_type : function<(var b : CTypes; var p : CParser; n : int) : int> //!< a struct, union or enum specifier's pool type (`c_records.das`); null for none
    init_count : function<(var b : CTypes; var p : CParser; init, elem : int) : int> //!< the count an unsized array takes from an initializer list (`c_inits.das`); null for none
    init_static : bool                      //!< a static object's initializer is being read, where a flexible array member takes a value
    compound_literal : function<(var b : CTypes; var p : CParser; n : int) : CirExpr?> //!< a compound literal's C-IR (`c_inits.das`); null for none
    expr_type : function<(var b : CTypes; var p : CParser; n : int) : int> //!< the pool type of an expression, which no conversion reaches (`typeof`); -1 with the error set
    constant_expr : function<(var b : CTypes; var p : CParser; n : int) : CirExpr?> //!< an `offsetof`, an alignment, a type trait or a `__builtin_constant_p` call's C-IR (`c_consts.das`); null for none
    opaque : table<int; COpaque>            //!< the records Dumper A writes as an opaque one (a `va_list`, glibc's `jmp_buf`): what the table holds for each
    va_record : int                         //!< the opaque `va_list` record, -1 until the unit names `__builtin_va_list`
    jmp_record : int                        //!< the opaque `jmp_buf` record glibc's `struct __jmp_buf_tag` is, -1 until it is built
    aligned_spelled : int                   //!< 1 when the unit spells an `aligned` attribute or `_Alignas`, 0 when not, -1 before the unit is scanned
    tags : table<int; int>                  //!< a tag's symbol to its pool record or enum type
    tag_undo : array<tuple<sym : int; was : int>>   //!< the tag bindings a block's end restores
    tag_marks : array<int>
    untyped_tags : table<int; string>       //!< a tag an own header defines that the builder does not type, and why
    defined_tags : table<string; bool>      //!< every `<kind> <tag>` a definition has named so far, in any scope
    tag_names_of : table<int; string>       //!< a record or enum specifier with a body to the name it takes (`c_tag_names`)
    typedef_defs : table<int; int2>         //!< a typedef name's one file-scope declaration (declaration, declarator), which a record built at an earlier use reads
    tag_defs : table<int; int>              //!< a tag's symbol to its one file-scope definition, built at the tag's first use
    tag_built : table<int; int>             //!< a record or enum specifier with a body to the pool type it defines
    tag_pending : array<int2>               //!< (definition, pool record) a use reached before the definition, not built yet
    complete_from : table<int; int>         //!< a record or enum built before its definition, to its definition's token: complete only past it
    layouts : table<int; CRecordLayout>     //!< a complete pool record to its layout
    library_tags : table<int; bool>         //!< the pool records and enums an own header defines, anchored where the unit first uses them
    anchored : table<int; bool>             //!< the pool records and enums a `record` or `enumdef` anchor names
    memo : LayoutMemo                       //!< the `packed` verdicts of the table's records
    anchor_at : CirLoc                      //!< the place of the declaration being read: a library record's anchor
    defining : int                          //!< above 0 while a definition is walked or built: where a specifier may define a tag
    in_type_name : int                      //!< above 0 while a type name is read, where no specifier defines a tag
    next_tag : int                          //!< the identity the next record or enum takes
    err : string
    macro_marks : CMacroMarks               //!< the macro facts the C-IR's macro fields take (`c_macros.das`)
}

//! One stretch of a unit's tokens the expansion of call `call` holds, `lo` to `hi`, and the site id
//! its node takes, -1 before one does.
struct CMacroRun {
    call : int
    lo : int
    hi : int
    site : int = -1
}

//! What `c_macros.das` knows of a unit's expansions (`ARCHITECTURE_MACROS.md`): each run of the
//! calls the C-IR may name, by call and by its stretch of tokens, outermost first; per call whether
//! the C-IR names it; the site ids handed out; the stretches of the expressions being built.
struct CMacroMarks {
    on : bool
    runs : array<CMacroRun>
    by_span : table<int64; array<int>>      //!< a stretch's `lo` and `hi` to its runs, the outermost call's first
    of_call : table<int; array<int>>        //!< a call to its runs, in token order
    kinds : array<int>                      //!< per call: `C_MARK_FN`, `C_MARK_OBJECT` or 0, the C-IR names none; -1 not asked yet
    per_site : array<bool>                  //!< per call: its expansion holds the value of a builtin of the site (`__LINE__`), through its body, the calls its body writes and the arguments it uses
    leaves_unknown : array<bool>            //!< per outermost call: Dumper A reads its expansion's leaves as unknown (`c_macros.das` `leaves_unknown`), a builtin of the site among them then no bar to its mark
    sites : int
    spans : array<int2>                     //!< the stretch of each expression being built, its first and last token, the innermost last
    named : array<int>                      //!< per expression being built, the outermost object-like call it takes the name of, -1 for none
    named_in : array<int>                   //!< per expression being built, that call or the one an expression around it took
}

//! The C-IR's function-like macro of a call (`docs/c-ir-spec.md` section 6.3) and its object-like
//! macro (section 6.2).
let C_MARK_FN = 1
let C_MARK_OBJECT = 2

//! Whether file name `file` of the unit (an index of the preprocessor's `names`) is a file of the
//! program: under the program root, when there is one, and not under the own headers' folder.
def c_in_program(var r : CTypes; unit : CUnit; file : int) : bool {
    if (!key_exists(r.in_program_of, file)) {
        let name = c_file_name(unit, file)
        let full = empty(r.program_dir) ? name : get_full_file_name(name)
        r.in_program_of[file] = (empty(r.library_dir) || !starts_with(name, r.library_dir)) && (empty(r.program_dir) || starts_with(full, r.program_dir))
    }
    return r.in_program_of?[file] ?? false
}

//! Open the builder over the dialect `target`, with an empty table; a declaration in a file whose
//! line-marker name starts with `library_dir`, the own libc headers' folder, adds no type, as
//! Dumper A dumps none of them ("" for none).
def c_types_open(var b : CTypes; target : CirTarget; library_dir : string) {
    b.tu.target = target
    b.library_dir = library_dir
    b.tu.types |> clear()
    b.index |> clear()
    b.pool |> clear()
    b.pool_index |> clear()
    b.used |> clear()
    b.quals |> clear()
    b.unqualified |> clear()
    b.typedefs |> clear()
    b.no_address_refs |> clear()
    b.switch_t = -1
    b.typedef_aligns |> clear()
    b.untyped |> clear()
    b.undo |> clear()
    b.marks |> clear()
    b.declared |> clear()
    b.tags |> clear()
    b.tag_undo |> clear()
    b.tag_marks |> clear()
    b.untyped_tags |> clear()
    b.defined_tags |> clear()
    b.tag_names_of |> clear()
    b.typedef_defs |> clear()
    b.tag_defs |> clear()
    b.tag_built |> clear()
    b.tag_pending |> clear()
    b.complete_from |> clear()
    b.layouts |> clear()
    b.library_tags |> clear()
    b.anchored |> clear()
    b.memo = LayoutMemo()
    b.anchor_at = CirLoc()
    b.defining = 0
    b.in_type_name = 0
    b.next_tag = 0
    b.prior |> clear()
    b.prototyped |> clear()
    b.library_functions |> clear()
    b.unit_items = -1
    b.aligned_spelled = -1
    b.opaque |> clear()
    b.va_record = -1
    b.jmp_record = -1
    b.err = ""
}

//! The error, at token `tok`: a construct clang rejects (`what` is invalid C there), so the unit
//! has no C-IR, as Dumper A's clang gives it none; no rejection follows another error.
def c_reject(var b : CTypes; p : CParser; tok : int; what : string) {
    b.err = "{c_where(p.unit, tok)}: {what} is invalid C, which clang rejects"
}

//! The first error, at token `tok`: valid C (`what`) the pinned clang reports as an error, which
//! stops Dumper A.
def c_clang_error(var b : CTypes; p : CParser; tok : int; what : string) {
    if (empty(b.err)) {
        b.err = "{c_where(p.unit, tok)}: {what}, an error of the pinned clang, which Dumper A refuses"
    }
}

//! Bind identifier `sym` to `id` in the innermost scope.
def c_ir_bind(var b : CTypes; sym : int; id : CId) {
    let had = key_exists(b.ids, sym)
    b.id_undo |> push((sym = sym, had = had, was = had ? b.ids?[sym] ?? id : id))
    b.ids[sym] = id
}

//! The first error, at token `tok`: a construct the builder does not type yet, and `why` after it.
def c_refuse(var b : CTypes; p : CParser; tok : int; what : string; why : string = "") {
    refuse(b, p, tok, what, why)
}

// the first error, at token `tok`: a construct the builder does not type yet, and `why` after it
def private refuse(var b : CTypes; p : CParser; tok : int; what : string; why : string = "") {
    if (empty(b.err)) {
        b.err = "{c_where(p.unit, tok)}: {what} is not typed yet{why}"
    }
}

//! Whether `t` is a struct, a union or an enum: a type of its own identity, which its `count`
//! holds (a record's and an enum's C-IR entry writes no `count`).
def c_is_tag_kind(t : CirType) : bool => t.k == "struct" || t.k == "union" || t.k == "enum"

//! The key a type is interned by, in the table or in the pool, as Dumper A keys it: an integer by
//! its width, sign and spelling; `double` and `long double` apart; a pointer, an array and a
//! function by the indices of their parts; a record and an enum by their identity.
def c_type_key(t : CirType) : string {
    if (c_is_tag_kind(t)) {
        return "tag:{t.count}"
    } elif (t.k == "int") {
        return "int:{t.w}:{t.is_signed}:{t.spell}"
    } elif (t.k == "float") {
        return t.w == 32 ? "float:32" : "float:64:{t.spell}"
    } elif (t.k == "ptr") {
        return "ptr:{t.to}"
    } elif (t.k == "array") {
        return "array:{t.elem}:{t.count}"
    } elif (t.k == "func") {
        let listed = join([for (x in t.params); string(x)], ",")
        return "func:{t.ret}:{listed}:{t.variadic}"
    }
    return t.k
}

// pool type `t`: the index it has, or the next one
def private pooled(var b : CTypes; var t : CirType) : int {
    let key = c_type_key(t)
    let known = b.pool_index?[key] ?? -1
    return known if (known >= 0)
    let idx = length(b.pool)
    b.pool |> emplace(t)
    b.pool_index[key] = idx
    b.quals |> push(0)
    b.used |> push(-1)
    b.unqualified |> push(idx)
    return idx
}

//! Pool type `t`: the index it has by its key, or the next one.
def c_pool_type(var b : CTypes; var t : CirType) : int => pooled(b, t)

//! The pool type of a reference to a builtin function, clang's `<builtin fn type>`: in the table
//! `void (...)`, which no other type of gnu17 is (`void f(...)` takes a parameter before `...`).
def c_builtin_fn_type(var b : CTypes) : int {
    var t = CirType(k = "func", ret = builtin_type(b, bit(CTok.VOID)), variadic = true)
    return pooled(b, t)
}

//! The qualifier bits of a pool type.
let C_CONST = 1
let C_VOLATILE = 2
let C_RESTRICT = 4

//! Pool type `t` with qualifiers `q` added: an array's element takes them (C11 6.7.3p9), a function
//! type none.
def c_qualified(var b : CTypes; t, q : int) : int {
    return t if (t < 0 || q == 0 || b.pool[t].k == "func")
    if (b.pool[t].k == "array") {
        let count = b.pool[t].count
        let elem = c_qualified(b, b.pool[t].elem, q)
        return array_of(b, elem, count)
    }
    let base = b.unqualified[t]
    let all = b.quals[t] | q
    let key = "q{all}:{base}"
    let known = b.pool_index?[key] ?? -1
    return known if (known >= 0)
    let idx = length(b.pool)
    var copy := b.pool[base]
    b.pool |> emplace(copy)
    b.pool_index[key] = idx
    b.quals |> push(all)
    b.used |> push(-1)
    b.unqualified |> push(base)
    return idx
}

// the qualifier bits of the qualifier keywords in list `at`
def private qualifiers_of(p : CParser; at : int) : int {
    var q = 0
    var n = at
    while (n >= 0) {
        let k = p.ast.nodes[n].op
        if (p.ast.nodes[n].kind == CNode.SPEC_KEYWORD) {
            q |= k == int(CTok.CONST) ? C_CONST : k == int(CTok.VOLATILE) ? C_VOLATILE : k == int(CTok.RESTRICT) ? C_RESTRICT : 0
        }
        n = p.ast.nodes[n].next
    }
    return q
}

// table entry `t` under `key`: the index it has, or the next one
def private intern(var b : CTypes; key : string; var t : CirType) : int {
    let known = b.index?[key] ?? -1
    return known if (known >= 0)
    let idx = length(b.tu.types)
    b.tu.types |> emplace(t)
    b.index[key] = idx
    return idx
}

//! The table index of pool type `pt`, interned with its parts first where no use reached it yet:
//! a pointer's target, an array's element, a function's result and then each parameter left to
//! right - the order Dumper A reads a type's spelling in. -1 for -1.
[arch(at="ARCHITECTURE_TYPES.md#c-types-order")]
def c_types_use(var b : CTypes; pt : int) : int {
    return -1 if (pt < 0)
    return b.used[pt] if (b.used[pt] >= 0)
    let opaque = opaque_spelling(b, pt)
    if (opaque >= 0) {
        let idx = c_types_use(b, opaque)
        b.used[pt] = idx
        return idx
    }
    if (c_is_tag_kind(b.pool[pt])) {
        let idx = tag_use(b, b.unqualified[pt])
        b.used[pt] = idx
        return idx
    }
    var t := b.pool[pt]
    if (t.k == "ptr") {
        t.to = c_types_use(b, t.to)
    } elif (t.k == "array") {
        t.elem = c_types_use(b, t.elem)
    } elif (t.k == "func") {
        t.ret = c_types_use(b, t.ret)
        for (i in range(length(t.params))) {
            t.params[i] = c_types_use(b, t.params[i])
        }
    }
    let key = c_type_key(t)
    t.name = ""
    let idx = intern(b, key, t)
    return idx
}

// the pool type Dumper A reads pool type `pt`'s spelling as, where the spelling carries an opaque
// record (`jmp_form`, `va_form`); -1 for any other type, the record itself included, and -1 with
// the error set for a shape whose spelling the builder does not read as Dumper A does
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-spellings")]
def private opaque_spelling(var b : CTypes; pt : int) : int {
    let u = b.unqualified[pt]
    if (b.jmp_record >= 0 && u != b.jmp_record && holds_tag(b, u, b.jmp_record)) {
        // a pointer to a function spells its own qualifiers inside its group (`(*const)`)
        let grouped = b.quals[pt] != 0 && b.pool[u].k == "ptr" && b.pool[b.unqualified[b.pool[u].to]].k == "func"
        let form = grouped ? JMP_UNREAD : jmp_form(b, u)
        if (form == JMP_UNREAD) {
            opaque_refused(b, "a type holding glibc's `jmp_buf` in a shape whose spelling Dumper A reads by its text")
            return -1
        }
        let spelled = form == JMP_POINTER ? c_pointer(b, b.jmp_record) : b.jmp_record
        return spelled == u ? -1 : spelled
    }
    let va = b.va_record
    if (va >= 0 && u != va) {
        let k = b.pool[u].k
        let to = k == "ptr" ? b.unqualified[b.pool[u].to] : k == "array" ? b.unqualified[b.pool[u].elem] : -1
        let linux = b.tu.target.long_w == 64
        // linux's `va_list` is the array of one record, msvc's the record
        let is_va_list = to >= 0 && (linux ? b.pool[to].k == "array" && b.unqualified[b.pool[to].elem] == va && b.pool[to].count == 1 : to == va)
        if (linux && k == "array" && to == va && b.pool[u].count == 1) {
            return va
        } elif (is_va_list || (k == "array" && to == va)) {
            opaque_refused(b, "a pointer to a `va_list` or an array of them")
        }
    }
    return -1
}

// the error at the declaration being read, a shape of an opaque record the builder does not read
def private opaque_refused(var b : CTypes; what : string) {
    if (empty(b.err)) {
        b.err = "{b.anchor_at.file}:{b.anchor_at.line}:{b.anchor_at.col}: {what} is not typed yet"
    }
}

// the shapes of a type holding glibc's `jmp_buf` record whose spelling (`struct __jmp_buf_tag`
// and the declarators around it) Dumper A reads as the record or a pointer to it: by its text, a
// pointer when the spelling ends in `*` or holds a literal `(*)`
let private JMP_RECORD = 0
let private JMP_POINTER = 1
let private JMP_UNREAD = 2

// the shape of type `u` holding the `jmp_buf` record: `jmp_buf` itself (an array of one record) is
// the record; a pointer to the record or to `jmp_buf` a pointer; a function whose parts are plain
// (no record, the record, `jmp_buf`, a pointer to either, or an unqualified pointer to such a
// function, which spells `(*)`) the record, or a pointer when a part spells `(*)`; an unqualified
// pointer to such a function a pointer. Any other shape is not read
def private jmp_form(b : CTypes; u : int) : int {
    let k = b.pool[u].k
    let rec = b.jmp_record
    if (k == "array") {
        return b.unqualified[b.pool[u].elem] == rec && b.pool[u].count == 1 ? JMP_RECORD : JMP_UNREAD
    } elif (k == "ptr") {
        let to = b.unqualified[b.pool[u].to]
        if (to == rec || (b.pool[to].k == "array" && jmp_form(b, to) == JMP_RECORD)) {
            return JMP_POINTER
        }
        return b.pool[to].k == "func" && jmp_function_star(b, to) >= 0 ? JMP_POINTER : JMP_UNREAD
    } elif (k == "func") {
        let star = jmp_function_star(b, u)
        return star < 0 ? JMP_UNREAD : star > 0 ? JMP_POINTER : JMP_RECORD
    }
    return JMP_UNREAD
}

// function `u`'s parts against `jmp_form`'s plain parts: 1 when one spells `(*)`, 0 when none
// does, -1 for a part of another shape
def private jmp_function_star(b : CTypes; u : int) : int {
    var star = jmp_part(b, b.pool[u].ret)
    for (q in b.pool[u].params) {
        return -1 if (star < 0)
        star |= jmp_part(b, q)
    }
    return star
}

// a function's part `t`: 0 a plain one (no record, the record, `jmp_buf`, a pointer to the record,
// a pointer to a type holding no record), 1 an unqualified pointer to a function or an array, which
// spells `(*)`, -1 another shape holding the record. A pointer to `jmp_buf` is -1: clang spells it
// `jmp_buf *`, no record in it, or `struct __jmp_buf_tag (*)[1]`, a `(*)`, and the pool keeps no
// typedef name to tell which
def private jmp_part(b : CTypes; t : int) : int {
    let u = b.unqualified[t]
    let rec = b.jmp_record
    let k = b.pool[u].k
    let to = k == "ptr" ? b.unqualified[b.pool[u].to] : -1
    // a pointer's own qualifier spells inside the group (`(*const)`), no literal `(*)`
    let paren_star = to >= 0 && (b.pool[to].k == "func" || b.pool[to].k == "array") && b.quals[t] == 0
    if (!holds_tag(b, u, rec)) {
        return paren_star ? 1 : 0
    } elif (u == rec || (k == "array" && jmp_form(b, u) == JMP_RECORD) || (k == "ptr" && to == rec)) {
        return 0
    } elif (k == "ptr" && b.pool[to].k == "func" && b.quals[t] == 0 && jmp_function_star(b, to) >= 0) {
        return 1
    }
    return -1
}

// whether pool type `t` holds record `tag` through its pointers, arrays and functions' parts
def private holds_tag(b : CTypes; t, tag : int) : bool {
    let u = b.unqualified[t]
    let k = b.pool[u].k
    if (u == tag) {
        return true
    } elif (k == "ptr") {
        return holds_tag(b, b.pool[u].to, tag)
    } elif (k == "array") {
        return holds_tag(b, b.pool[u].elem, tag)
    } elif (k != "func") {
        return false
    }
    return true if (holds_tag(b, b.pool[u].ret, tag))
    for (q in b.pool[u].params) {
        return true if (holds_tag(b, q, tag))
    }
    return false
}

//! Pool record `pt` made the opaque record `name` Dumper A writes (`converter/ARCHITECTURE.md`
//! section 2): one field `field` of pool type `field_t`, of size `size` and alignment `align`.
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-opaque")]
def c_make_opaque(var b : CTypes; pt : int; name : string; size, align : int; field : string; field_t : int) {
    b.opaque[pt] = COpaque(name = name, field = field, field_t = field_t, size = size, align = align)
}

//! Whether a typedef name of pool type `t` hides glibc's `jmp_buf` record from Dumper A: `t` holds
//! the record and is no array of one of it. clang spells a use of such a name by the name, so a
//! function holding it spells no record where the pool holds one; an array of one decays to a
//! pointer to its element, spelled as the record.
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-opaque")]
def c_jmp_typedef_hides(b : CTypes; t : int) : bool {
    let u = b.unqualified[t]
    let one_record = b.pool[u].k == "array" && jmp_form(b, u) == JMP_RECORD
    return b.jmp_record >= 0 && holds_tag(b, u, b.jmp_record) && !one_record
}

//! Whether pool type `t` holds glibc's `jmp_buf` record through its pointers, arrays and
//! functions' parts.
def c_holds_jmp(b : CTypes; t : int) : bool => b.jmp_record >= 0 && holds_tag(b, t, b.jmp_record)

//! The pool type clang's `__builtin_va_list` names (`va_builtin`).
def c_va_builtin(var b : CTypes) : int => va_builtin(b)

// the pool type clang's `__builtin_va_list` names: the opaque `va_list` record of `unsigned long
// long words[3]` (24 bytes) under linux, where the type is `struct __va_list_tag[1]` and so an
// array of one record, and of `words[1]` (8 bytes) under msvc, where it is a `char *` held whole
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-va")]
def private va_builtin(var b : CTypes) : int {
    let msvc = b.tu.target.long_w != 64
    if (b.va_record < 0) {
        var t = CirType(k = "struct", name = "va_list", count = b.next_tag, size = -1, align = -1, w = 32)
        b.next_tag++
        b.va_record = pooled(b, t)
        let words = array_of(b, c_builtin(b, "unsigned long long"), msvc ? 1 : 3)
        c_make_opaque(b, b.va_record, "va_list", msvc ? 8 : 24, 8, "words", words)
        // clang's `va_list` is laid out as the opaque record is
        b.pool[b.va_record].fields |> emplace(CirField(name = "words", t = words))
        var layout = CRecordLayout(size = msvc ? 8l : 24l, align = 8, required_align = 8)
        layout.offsets |> push(0l)
        b.layouts[b.va_record] <- layout
    }
    return msvc ? b.va_record : array_of(b, b.va_record, 1)
}

// the table index of opaque record `pt` (`COpaque`): Dumper A builds it from its field's type,
// which enters the table first, with its size and alignment; it is anchored nowhere
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-opaque")]
def private opaque_use(var b : CTypes; pt : int) : int {
    let view = b.opaque?[pt] ?? COpaque()
    let field_t = c_types_use(b, view.field_t)
    var slot := b.pool[pt]
    slot.fields |> clear()
    slot.name = view.name
    let idx = intern(b, c_type_key(slot), slot)
    b.used[pt] = idx
    b.tu.types[idx].fields |> emplace(CirField(name = view.field, t = field_t))
    var layout = CRecordLayout(size = int64(view.size), align = view.align, required_align = view.align)
    layout.offsets |> push(0l)
    var err : string
    if (!c_layout_into_cir(b.tu, b.memo, idx, layout, err) && empty(b.err)) {
        b.err = err
    }
    return idx
}

// the table index of unqualified pool record or enum `pt`: its own slot first, so a pointer to it
// among its fields resolves, then each field's type in order and the field's `dims` enums, then
// its layout with the `packed` verdict; a record no definition completes is size and alignment -1.
// One an own header defines is anchored here, at the declaration being read
[arch(at="ARCHITECTURE_RECORDS.md#c-records-order")]
def private tag_use(var b : CTypes; pt : int) : int {
    return b.used[pt] if (b.used[pt] >= 0)
    if (key_exists(b.opaque, pt)) {
        return opaque_use(b, pt)
    }
    var slot := b.pool[pt]
    slot.fields |> clear()
    let idx = intern(b, c_type_key(slot), slot)
    b.used[pt] = idx
    if (b.pool[pt].k != "enum") {
        var fields := b.pool[pt].fields
        for (f in fields) {
            f.t = c_types_use(b, f.t)
            for (dim in f.dims) {
                dim.enum_t = empty(dim.item) ? 0 : c_types_use(b, dim.enum_t)
            }
        }
        b.tu.types[idx].fields <- fields
        if (key_exists(b.layouts, pt)) {
            var err : string
            if (!c_layout_into_cir(b.tu, b.memo, idx, b.layouts[pt], err) && empty(b.err)) {
                b.err = err
            }
        }
    }
    if (key_exists(b.library_tags, pt) && !key_exists(b.anchored, pt) && (b.pool[pt].k == "enum" || key_exists(b.layouts, pt))) {
        b.anchored[pt] = true
        let name = b.pool[pt].name
        b.tu.decls |> push(new CirDecl(k = b.pool[pt].k == "enum" ? "enumdef" : "record", name = name, c_name = name, t = idx, loc = b.anchor_at))
    }
    return idx
}

def private int_type(var b : CTypes; w : int; is_signed : bool; spell : string) : int {
    var t = CirType(k = "int", w = w, is_signed = is_signed, spell = spell)
    return pooled(b, t)
}

def private pointer(var b : CTypes; to : int) : int {
    var t = CirType(k = "ptr", to = to)
    return pooled(b, t)
}

def private array_of(var b : CTypes; elem, count : int) : int {
    var t = CirType(k = "array", elem = elem, count = count)
    return pooled(b, t)
}

//! The size in bytes pool type `t` has as clang lays it out: a scalar's width, a pointer's and a
//! function's the pointer width, an enum's 4, an array its count of elements, a complete record its
//! layout's; -1 for a type without one.
def c_type_size(b : CTypes; t : int) : int64 {
    let u = b.unqualified[t]
    let k = b.pool[u].k
    if (k == "int" || k == "float") {
        return int64(b.pool[u].w / 8)
    } elif (k == "ptr" || k == "func") {
        return int64(b.tu.target.ptr_w / 8)
    } elif (k == "enum") {
        return 4l
    } elif (k == "array" && b.pool[u].count >= 0) {
        let elem = c_type_size(b, b.pool[u].elem)
        return elem < 0l ? -1l : int64(b.pool[u].count) * elem
    }
    var size = -1l
    if (k == "struct" || k == "union") {
        get(b.layouts, u) $(l) {
            size = l.size
        }
    }
    return size
}

//! The alignment in bytes pool type `t` has as clang lays it out: a scalar's size, an array's
//! element's, a complete record's layout's; -1 for a type without one.
def c_type_align(b : CTypes; t : int) : int {
    let u = b.unqualified[t]
    let k = b.pool[u].k
    if (k == "array") {
        return c_type_align(b, b.pool[u].elem)
    }
    var align = int(c_type_size(b, u))
    if (k == "struct" || k == "union") {
        align = -1
        get(b.layouts, u) $(l) {
            align = l.align
        }
    }
    return align
}

// the C library functions clang declares itself, with the prototypes the pinned clang gives them
// (its implicit declarations, read off `-ast-dump=json`, the same under both dialects), in
// `c_builtin_spelled`'s spellings, and whether each is variadic
let private LIBRARY_BUILTINS <- {
    "_Exit" => ("void", ["int"], false),
    "abort" => ("void", array<string>(), false),
    "abs" => ("int", ["int"], false),
    "acos" => ("double", ["double"], false),
    "acosf" => ("float", ["float"], false),
    "acosl" => ("long double", ["long double"], false),
    "alloca" => ("void*", ["size_t"], false),
    "asin" => ("double", ["double"], false),
    "asinf" => ("float", ["float"], false),
    "asinl" => ("long double", ["long double"], false),
    "atan" => ("double", ["double"], false),
    "atan2" => ("double", ["double", "double"], false),
    "atan2f" => ("float", ["float", "float"], false),
    "atan2l" => ("long double", ["long double", "long double"], false),
    "atanf" => ("float", ["float"], false),
    "atanl" => ("long double", ["long double"], false),
    "bcmp" => ("int", ["const void*", "const void*", "size_t"], false),
    "bcopy" => ("void", ["const void*", "void*", "size_t"], false),
    "bzero" => ("void", ["void*", "size_t"], false),
    "calloc" => ("void*", ["size_t", "size_t"], false),
    "cbrt" => ("double", ["double"], false),
    "cbrtf" => ("float", ["float"], false),
    "cbrtl" => ("long double", ["long double"], false),
    "ceil" => ("double", ["double"], false),
    "ceilf" => ("float", ["float"], false),
    "ceill" => ("long double", ["long double"], false),
    "copysign" => ("double", ["double", "double"], false),
    "copysignf" => ("float", ["float", "float"], false),
    "copysignl" => ("long double", ["long double", "long double"], false),
    "cos" => ("double", ["double"], false),
    "cosf" => ("float", ["float"], false),
    "cosh" => ("double", ["double"], false),
    "coshf" => ("float", ["float"], false),
    "coshl" => ("long double", ["long double"], false),
    "cosl" => ("long double", ["long double"], false),
    "erf" => ("double", ["double"], false),
    "erfc" => ("double", ["double"], false),
    "erfcf" => ("float", ["float"], false),
    "erfcl" => ("long double", ["long double"], false),
    "erff" => ("float", ["float"], false),
    "erfl" => ("long double", ["long double"], false),
    "exit" => ("void", ["int"], false),
    "exp" => ("double", ["double"], false),
    "exp2" => ("double", ["double"], false),
    "exp2f" => ("float", ["float"], false),
    "exp2l" => ("long double", ["long double"], false),
    "expf" => ("float", ["float"], false),
    "expl" => ("long double", ["long double"], false),
    "expm1" => ("double", ["double"], false),
    "expm1f" => ("float", ["float"], false),
    "expm1l" => ("long double", ["long double"], false),
    "fabs" => ("double", ["double"], false),
    "fabsf" => ("float", ["float"], false),
    "fabsl" => ("long double", ["long double"], false),
    "fdim" => ("double", ["double", "double"], false),
    "fdimf" => ("float", ["float", "float"], false),
    "fdiml" => ("long double", ["long double", "long double"], false),
    "floor" => ("double", ["double"], false),
    "floorf" => ("float", ["float"], false),
    "floorl" => ("long double", ["long double"], false),
    "fma" => ("double", ["double", "double", "double"], false),
    "fmaf" => ("float", ["float", "float", "float"], false),
    "fmal" => ("long double", ["long double", "long double", "long double"], false),
    "fmax" => ("double", ["double", "double"], false),
    "fmaxf" => ("float", ["float", "float"], false),
    "fmaxl" => ("long double", ["long double", "long double"], false),
    "fmin" => ("double", ["double", "double"], false),
    "fminf" => ("float", ["float", "float"], false),
    "fminl" => ("long double", ["long double", "long double"], false),
    "fmod" => ("double", ["double", "double"], false),
    "fmodf" => ("float", ["float", "float"], false),
    "fmodl" => ("long double", ["long double", "long double"], false),
    "free" => ("void", ["void*"], false),
    "frexp" => ("double", ["double", "int*"], false),
    "frexpf" => ("float", ["float", "int*"], false),
    "frexpl" => ("long double", ["long double", "int*"], false),
    "hypot" => ("double", ["double", "double"], false),
    "hypotf" => ("float", ["float", "float"], false),
    "hypotl" => ("long double", ["long double", "long double"], false),
    "ilogb" => ("int", ["double"], false),
    "ilogbf" => ("int", ["float"], false),
    "ilogbl" => ("int", ["long double"], false),
    "index" => ("char*", ["const char*", "int"], false),
    "isalnum" => ("int", ["int"], false),
    "isalpha" => ("int", ["int"], false),
    "isblank" => ("int", ["int"], false),
    "iscntrl" => ("int", ["int"], false),
    "isdigit" => ("int", ["int"], false),
    "isgraph" => ("int", ["int"], false),
    "islower" => ("int", ["int"], false),
    "isprint" => ("int", ["int"], false),
    "ispunct" => ("int", ["int"], false),
    "isspace" => ("int", ["int"], false),
    "isupper" => ("int", ["int"], false),
    "isxdigit" => ("int", ["int"], false),
    "labs" => ("long", ["long"], false),
    "ldexp" => ("double", ["double", "int"], false),
    "ldexpf" => ("float", ["float", "int"], false),
    "ldexpl" => ("long double", ["long double", "int"], false),
    "lgamma" => ("double", ["double"], false),
    "lgammaf" => ("float", ["float"], false),
    "lgammal" => ("long double", ["long double"], false),
    "llabs" => ("long long", ["long long"], false),
    "llrint" => ("long long", ["double"], false),
    "llrintf" => ("long long", ["float"], false),
    "llrintl" => ("long long", ["long double"], false),
    "llround" => ("long long", ["double"], false),
    "llroundf" => ("long long", ["float"], false),
    "llroundl" => ("long long", ["long double"], false),
    "log" => ("double", ["double"], false),
    "log10" => ("double", ["double"], false),
    "log10f" => ("float", ["float"], false),
    "log10l" => ("long double", ["long double"], false),
    "log1p" => ("double", ["double"], false),
    "log1pf" => ("float", ["float"], false),
    "log1pl" => ("long double", ["long double"], false),
    "log2" => ("double", ["double"], false),
    "log2f" => ("float", ["float"], false),
    "log2l" => ("long double", ["long double"], false),
    "logb" => ("double", ["double"], false),
    "logbf" => ("float", ["float"], false),
    "logbl" => ("long double", ["long double"], false),
    "logf" => ("float", ["float"], false),
    "logl" => ("long double", ["long double"], false),
    "lrint" => ("long", ["double"], false),
    "lrintf" => ("long", ["float"], false),
    "lrintl" => ("long", ["long double"], false),
    "lround" => ("long", ["double"], false),
    "lroundf" => ("long", ["float"], false),
    "lroundl" => ("long", ["long double"], false),
    "malloc" => ("void*", ["size_t"], false),
    "memchr" => ("void*", ["const void*", "int", "size_t"], false),
    "memcmp" => ("int", ["const void*", "const void*", "size_t"], false),
    "memcpy" => ("void*", ["void*", "const void*", "size_t"], false),
    "memmove" => ("void*", ["void*", "const void*", "size_t"], false),
    "memset" => ("void*", ["void*", "int", "size_t"], false),
    "modf" => ("double", ["double", "double*"], false),
    "modff" => ("float", ["float", "float*"], false),
    "modfl" => ("long double", ["long double", "long double*"], false),
    "nan" => ("double", ["const char*"], false),
    "nanf" => ("float", ["const char*"], false),
    "nanl" => ("long double", ["const char*"], false),
    "nearbyint" => ("double", ["double"], false),
    "nearbyintf" => ("float", ["float"], false),
    "nearbyintl" => ("long double", ["long double"], false),
    "nextafter" => ("double", ["double", "double"], false),
    "nextafterf" => ("float", ["float", "float"], false),
    "nextafterl" => ("long double", ["long double", "long double"], false),
    "nexttoward" => ("double", ["double", "long double"], false),
    "nexttowardf" => ("float", ["float", "long double"], false),
    "nexttowardl" => ("long double", ["long double", "long double"], false),
    "pow" => ("double", ["double", "double"], false),
    "powf" => ("float", ["float", "float"], false),
    "powl" => ("long double", ["long double", "long double"], false),
    "printf" => ("int", ["const char*"], true),
    "realloc" => ("void*", ["void*", "size_t"], false),
    "remainder" => ("double", ["double", "double"], false),
    "remainderf" => ("float", ["float", "float"], false),
    "remainderl" => ("long double", ["long double", "long double"], false),
    "remquo" => ("double", ["double", "double", "int*"], false),
    "remquof" => ("float", ["float", "float", "int*"], false),
    "remquol" => ("long double", ["long double", "long double", "int*"], false),
    "rindex" => ("char*", ["const char*", "int"], false),
    "rint" => ("double", ["double"], false),
    "rintf" => ("float", ["float"], false),
    "rintl" => ("long double", ["long double"], false),
    "round" => ("double", ["double"], false),
    "roundf" => ("float", ["float"], false),
    "roundl" => ("long double", ["long double"], false),
    "scalbln" => ("double", ["double", "long"], false),
    "scalblnf" => ("float", ["float", "long"], false),
    "scalblnl" => ("long double", ["long double", "long"], false),
    "scalbn" => ("double", ["double", "int"], false),
    "scalbnf" => ("float", ["float", "int"], false),
    "scalbnl" => ("long double", ["long double", "int"], false),
    "scanf" => ("int", ["const char* restrict"], true),
    "sin" => ("double", ["double"], false),
    "sinf" => ("float", ["float"], false),
    "sinh" => ("double", ["double"], false),
    "sinhf" => ("float", ["float"], false),
    "sinhl" => ("long double", ["long double"], false),
    "sinl" => ("long double", ["long double"], false),
    "snprintf" => ("int", ["char* restrict", "size_t", "const char* restrict"], true),
    "sprintf" => ("int", ["char* restrict", "const char* restrict"], true),
    "sqrt" => ("double", ["double"], false),
    "sqrtf" => ("float", ["float"], false),
    "sqrtl" => ("long double", ["long double"], false),
    "sscanf" => ("int", ["const char* restrict", "const char* restrict"], true),
    "stpcpy" => ("char*", ["char*", "const char*"], false),
    "stpncpy" => ("char*", ["char*", "const char*", "size_t"], false),
    "strcasecmp" => ("int", ["const char*", "const char*"], false),
    "strcat" => ("char*", ["char*", "const char*"], false),
    "strchr" => ("char*", ["const char*", "int"], false),
    "strcmp" => ("int", ["const char*", "const char*"], false),
    "strcpy" => ("char*", ["char*", "const char*"], false),
    "strcspn" => ("size_t", ["const char*", "const char*"], false),
    "strdup" => ("char*", ["const char*"], false),
    "strerror" => ("char*", ["int"], false),
    "strlen" => ("size_t", ["const char*"], false),
    "strncasecmp" => ("int", ["const char*", "const char*", "size_t"], false),
    "strncat" => ("char*", ["char*", "const char*", "size_t"], false),
    "strncmp" => ("int", ["const char*", "const char*", "size_t"], false),
    "strncpy" => ("char*", ["char*", "const char*", "size_t"], false),
    "strndup" => ("char*", ["const char*", "size_t"], false),
    "strpbrk" => ("char*", ["const char*", "const char*"], false),
    "strrchr" => ("char*", ["const char*", "int"], false),
    "strspn" => ("size_t", ["const char*", "const char*"], false),
    "strstr" => ("char*", ["const char*", "const char*"], false),
    "strtod" => ("double", ["const char*", "char**"], false),
    "strtof" => ("float", ["const char*", "char**"], false),
    "strtok" => ("char*", ["char*", "const char*"], false),
    "strtol" => ("long", ["const char*", "char**", "int"], false),
    "strtold" => ("long double", ["const char*", "char**"], false),
    "strtoll" => ("long long", ["const char*", "char**", "int"], false),
    "strtoul" => ("unsigned long", ["const char*", "char**", "int"], false),
    "strtoull" => ("unsigned long long", ["const char*", "char**", "int"], false),
    "strxfrm" => ("size_t", ["char*", "const char*", "size_t"], false),
    "tan" => ("double", ["double"], false),
    "tanf" => ("float", ["float"], false),
    "tanh" => ("double", ["double"], false),
    "tanhf" => ("float", ["float"], false),
    "tanhl" => ("long double", ["long double"], false),
    "tanl" => ("long double", ["long double"], false),
    "tgamma" => ("double", ["double"], false),
    "tgammaf" => ("float", ["float"], false),
    "tgammal" => ("long double", ["long double"], false),
    "tolower" => ("int", ["int"], false),
    "toupper" => ("int", ["int"], false),
    "trunc" => ("double", ["double"], false),
    "truncf" => ("float", ["float"], false),
    "truncl" => ("long double", ["long double"], false)
}

//! The pool function type clang's implicit declaration gives C library function `sym` when a
//! declaration of it, not `static`, is the first the unit makes (no own header declares it
//! either); -1 otherwise.
def c_library_function(var b : CTypes; var p : CParser; sym : int) : int {
    return -1 if (key_exists(b.prior, sym) || key_exists(b.library_functions, sym))
    return library_builtin(b, c_symbol_text(p.unit, sym))
}

//! A declaration of C library function `sym` of pool type `own`, `proto` when it has a prototype,
//! against the library's type `lib` (`c_library_function`), as clang merges it: one with no prototype
//! compatible with the library's (no `...`, every parameter its own promoted type) takes the
//! library's prototype as its composite (`extern void exit();` is `void (int)`); any other type
//! than the library's has the library's type interned first, as Dumper A reads it before the
//! declaration, and keeps its own; a prototype with another integer result than the library's
//! records the library's for its calls. False with the error set for a prototype that differs
//! otherwise, which Dumper A does not lower.
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-library")]
def c_library_redeclared(var b : CTypes; var p : CParser; sym, own, lib : int; proto : bool; tok : int) : bool {
    assume lt = b.pool[lib]
    if (!proto) {
        var compatible = !lt.variadic
        for (q in lt.params) {
            let u = b.unqualified[q]
            compatible = compatible && c_promoted(b, u) == u
        }
        if (compatible) {
            b.prior[sym] = lib
            b.prototyped[sym] = true
            return true
        }
        c_types_use(b, lib)
        return true
    }
    assume ot = b.pool[b.unqualified[own]]
    return true if (b.unqualified[own] == lib)
    var same_params = ot.variadic == lt.variadic && length(ot.params) == length(lt.params)
    for (q, l in ot.params, lt.params) {
        same_params = same_params && (b.unqualified[q] == b.unqualified[l] || (data_pointer(b, q) && data_pointer(b, l)))
    }
    let ret_o = b.unqualified[ot.ret]
    let ret_l = b.unqualified[lt.ret]
    let integers = b.pool[ret_o].k == "int" && b.pool[ret_l].k == "int" && b.pool[ret_o].spell != "_Bool" && b.pool[ret_l].spell != "_Bool"
    if (!same_params || (ret_o != ret_l && !integers)) {
        refuse(b, p, tok, "'{c_symbol_text(p.unit, sym)}' declared with another type than the C library's", " (C99 6.2.7; Dumper A does not lower it)")
        return false
    }
    c_types_use(b, lib)
    if (ret_o != ret_l) {
        b.library_results[sym] = ret_l
    }
    return true
}

// whether pool type `t` is a pointer to an object type
def private data_pointer(b : CTypes; t : int) : bool {
    let u = b.unqualified[t]
    return b.pool[u].k == "ptr" && b.pool[b.unqualified[b.pool[u].to]].k != "func"
}

// the pool function type clang gives C library function `name`, -1 for a name it does not know
def private library_builtin(var b : CTypes; name : string) : int {
    var t = -1
    get(LIBRARY_BUILTINS, name) $(proto) {
        var params <- [for (q in proto._1); c_builtin_spelled(b, q)]
        t = function_of(b, c_builtin_spelled(b, proto._0), params, proto._2)
    }
    return t
}

//! The pool type of a builtin prototype's spelling `s`: a spelling `c_builtin` reads, `size_t`,
//! `uint64` (the dialect's 64-bit `unsigned long` or `unsigned long long`), a leading `const` on
//! the pointee, a trailing `*` and `restrict` (dropped).
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-builtins")]
def c_builtin_spelled(var b : CTypes; s : string) : int {
    // a pointer's own `restrict` reaches no node: a slot converts to its type unqualified
    let rest = ends_with(s, " restrict") ? slice(s, 0, length(s) - length(" restrict")) : s
    if (ends_with(rest, "*")) {
        return c_pointer(b, c_builtin_spelled(b, slice(rest, 0, length(rest) - 1)))
    }
    if (starts_with(rest, "const ")) {
        return c_qualified(b, c_builtin_spelled(b, slice(rest, length("const "))), C_CONST)
    }
    if (rest == "size_t" || rest == "uint64") {
        return c_builtin(b, b.tu.target.long_w == 64 ? "unsigned long" : "unsigned long long")
    }
    return c_builtin(b, rest)
}

//! The pool type of a pointer to pool type `to`.
def c_pointer(var b : CTypes; to : int) : int => pointer(b, to)

//! The pool type of an array of `count` pool types `elem`, -1 for an unknown count.
def c_array(var b : CTypes; elem, count : int) : int => array_of(b, elem, count)

//! The pool type of the function returning `ret` with the parameter types `params`.
def c_function(var b : CTypes; ret : int; var params : array<int>; variadic : bool) : int => function_of(b, ret, params, variadic)

//! The pool type of builtin type spelling `spell` as clang spells it (`int`, `unsigned long`,
//! `double`, ...); -1 for any other spelling.
def c_builtin(var b : CTypes; spell : string) : int {
    let plain = starts_with(spell, "unsigned ") ? slice(spell, length("unsigned ")) : spell
    for (entry in BUILTINS) {
        if (entry.spell == plain) {
            return builtin_type(b, plain == spell ? entry.set : entry.set | bit(CTok.UNSIGNED))
        }
    }
    return -1
}

def private function_of(var b : CTypes; ret : int; var params : array<int>; variadic : bool) : int {
    var t = CirType(k = "func", ret = ret, variadic = variadic)
    t.params <- [for (x in params); b.unqualified[x]]
    return pooled(b, t)
}

// the bit of a builtin type keyword in a specifier set, by its place after `void`; a second
// `long` is bit `LONG_LONG`
def private bit(k : CTok) : int => 1 << (int(k) - int(CTok.VOID))

let private LONG_LONG = 1 << 12

// the builtin specifier sets and the type each one is, as clang spells it; `w` -1 is the dialect's
// `int`, -2 its `long`, -3 its `long long`, -4 plain `char` (signed as the dialect says)
let private BUILTINS <- [
    (set = bit(CTok.VOID), k = "void", w = 0, sign = false, spell = "void"),
    (set = bit(CTok.BOOL), k = "int", w = 8, sign = false, spell = "_Bool"),
    (set = bit(CTok.CHAR), k = "int", w = -4, sign = false, spell = "char"),
    (set = bit(CTok.CHAR) | bit(CTok.SIGNED), k = "int", w = 8, sign = true, spell = "signed char"),
    (set = bit(CTok.CHAR) | bit(CTok.UNSIGNED), k = "int", w = 8, sign = false, spell = "unsigned char"),
    (set = bit(CTok.SHORT), k = "int", w = 16, sign = true, spell = "short"),
    (set = bit(CTok.INT), k = "int", w = -1, sign = true, spell = "int"),
    (set = bit(CTok.LONG), k = "int", w = -2, sign = true, spell = "long"),
    (set = bit(CTok.LONG) | LONG_LONG, k = "int", w = -3, sign = true, spell = "long long"),
    (set = bit(CTok.FLOAT), k = "float", w = 32, sign = false, spell = "float"),
    (set = bit(CTok.DOUBLE), k = "float", w = 64, sign = false, spell = "double"),
    (set = bit(CTok.LONG) | bit(CTok.DOUBLE), k = "float", w = 64, sign = false, spell = "long double")]

// the pool type of builtin specifier set `set`, -1 for a set that is none: `int` and `signed`
// fold into the set they qualify, and `unsigned` adds `unsigned ` to the spelling of every
// integer but the `char`s, which spell their sign themselves
[arch(at="ARCHITECTURE_TYPES.md#c-types-specifiers")]
def private builtin_type(var b : CTypes; set : int) : int {
    let unsigned_bit = bit(CTok.UNSIGNED)
    let has_unsigned = (set & unsigned_bit) != 0
    var core = set & ~bit(CTok.SIGNED) & ~bit(CTok.INT) & ~unsigned_bit
    if (core == 0) {
        core = bit(CTok.INT)
    } elif (core == bit(CTok.CHAR)) {
        core = set & ~bit(CTok.INT)
    }
    for (entry in BUILTINS) {
        continue if (entry.set != core)
        if (entry.k == "void") {
            var t = CirType(k = "void")
            return pooled(b, t)
        } elif (entry.k == "float") {
            var t = CirType(k = "float", w = entry.w, spell = entry.spell)
            return pooled(b, t)
        }
        let target = b.tu.target
        let w = entry.w == -1 ? target.int_w : entry.w == -2 ? target.long_w : entry.w == -3 ? target.llong_w : entry.w == -4 ? 8 : entry.w
        let sign = entry.w != -4 && entry.sign && !has_unsigned
        let spell = has_unsigned && entry.w != 8 && entry.w != -4 ? "unsigned {entry.spell}" : entry.spell
        return int_type(b, w, sign, spell)
    }
    panic("a builtin specifier set the parser admits has no type")
}

// the attribute words that change the type they stand on
let private TYPE_ATTRIBUTES <- ["mode", "__mode__", "vector_size", "__vector_size__", "ext_vector_type", "__ext_vector_type__"]

// the attributes Dumper A drops (they change nothing a das run observes), reads (`aligned`,
// `packed`), accepts as a plain call (`musttail`), those clang ignores, which reach no node of its
// dump, and the calling conventions, which x86-64 ignores or Dumper A strips; any other fails closed, as Dumper A fails (`converter/ARCHITECTURE_DUMPER.md`)
let private KNOWN_ATTRIBUTES <- {"noinline", "unused", "used", "const", "pure", "always_inline", "nothrow", "cold", "hot",
    "visibility", "format", "nonnull", "malloc", "warn_unused_result", "deprecated", "weak", "may_alias", "section", "leaf",
    "no_instrument_function", "alloc_size", "returns_nonnull", "nodebug", "fallthrough", "gnu_inline", "noreturn", "mode",
    "aligned", "packed", "musttail", "noclone", "noipa", "optimize", "externally_visible", "scalar_storage_order",
    "vector_size", "ext_vector_type", "stdcall", "cdecl", "fastcall", "thiscall", "vectorcall", "ms_abi"}

//! The names attribute node `n` lists (`__attribute__((a, b(x)))` lists `a` and `b`), each with
//! `__` around it removed.
def c_attribute_names(p : CParser; n : int) : array<tuple<name : string; tok : int>> {
    var names : array<tuple<name : string; tok : int>>
    let node = p.ast.nodes[n]
    var depth = 0
    var expect_name = false
    for (t in range(node.a + 1, node.b + 1)) {
        let word = c_spelling(p.unit, t)
        if (word == "(") {
            depth++
            expect_name = depth == 2
        } elif (word == ")") {
            depth--
        } elif (word == "," && depth == 2) {
            expect_name = true
        } elif (expect_name && depth == 2) {
            let bare = starts_with(word, "__") && ends_with(word, "__") && length(word) > 4 ? slice(word, 2, length(word) - 2) : word
            names |> push((name = bare, tok = t))
            expect_name = false
        }
    }
    return <- names
}

//! False with the error set when list `at` holds an attribute naming one of `TYPE_ATTRIBUTES`, or
//! one Dumper A neither drops nor reads (`KNOWN_ATTRIBUTES`); `mode_read` where the caller reads
//! `mode` (`c_mode_type`).
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-attributes")]
def c_plain_attributes(var b : CTypes; var p : CParser; at : int; mode_read : bool = false) : bool {
    var n = at
    while (n >= 0) {
        if (p.ast.nodes[n].kind == CNode.ATTRIBUTE) {
            for (named in c_attribute_names(p, n)) {
                if (!key_exists(KNOWN_ATTRIBUTES, named.name)) {
                    refuse(b, p, named.tok, "the attribute '{named.name}'", ", which Dumper A neither drops nor reads")
                    return false
                } elif (named.name == "noreturn" && !key_exists(b.noreturn_lists, at)) {
                    refuse(b, p, named.tok, "a `noreturn` attribute other than on a function's declaration", ", which clang puts in the type of every function the type holds")
                    return false
                }
            }
            for (t in range(p.ast.nodes[n].a, p.ast.nodes[n].b + 1)) {
                let word = c_spelling(p.unit, t)
                if (has_value(TYPE_ATTRIBUTES, word) && !(mode_read && (word == "mode" || word == "__mode__"))) {
                    refuse(b, p, t, "the attribute '{c_spelling(p.unit, t)}', which changes a type,")
                    return false
                }
            }
        }
        n = p.ast.nodes[n].next
    }
    return true
}

// the integer modes GCC's `mode` attribute names, and their widths (`word` is x86-64's 64 bits)
let private MODE_WIDTHS <- {"QI" => 8, "byte" => 8, "HI" => 16, "SI" => 32, "DI" => 64, "word" => 64}

// the integer spellings clang gives a mode's width, signed and unsigned, before the 64-bit one
let private MODE_SPELLINGS <- {8 => ("signed char", "unsigned char"), 16 => ("short", "unsigned short"), 32 => ("int", "unsigned int")}

//! Pool type `t` with the `mode(M)` attribute of list `at` applied, as clang types it: an integer
//! or an enum becomes the integer of `M`'s width and its own sign (`QI` and `byte` a `signed char`
//! or `unsigned char`, `HI` a `short`, `SI` an `int`, `DI` and `word` the dialect's 64-bit
//! `long` or `long long`); `t` when the list names no mode; -1 with the error set for another mode
//! or another type (a pointer, a floating type, plain `char`, `_Bool`).
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-mode")]
def c_mode_type(var b : CTypes; var p : CParser; at : int; t : int) : int {
    var n = at
    var typed = t
    while (n >= 0) {
        let node = p.ast.nodes[n]
        if (node.kind == CNode.ATTRIBUTE) {
            for (k in range(node.a, node.b + 1)) {
                let word = c_spelling(p.unit, k)
                if (word == "mode" || word == "__mode__") {
                    typed = moded(b, p, k, node.b, typed)
                    return -1 if (typed < 0)
                }
            }
        }
        n = node.next
    }
    return typed
}

// pool type `t` under the `mode` attribute whose word is token `k`, the attribute ending at token
// `last`; -1 with the error set for one clang's answer the builder does not give
def private moded(var b : CTypes; var p : CParser; at, last, t : int) : int {
    var name = at + 3 <= last && c_spelling(p.unit, at + 1) == "(" && c_spelling(p.unit, at + 3) == ")" ? c_spelling(p.unit, at + 2) : ""
    if (starts_with(name, "__") && ends_with(name, "__") && length(name) > 4) {
        name = slice(name, 2, length(name) - 2)
    }
    let u = b.unqualified[t]
    let k = b.pool[u].k
    let integer = (k == "int" && b.pool[u].spell != "char" && b.pool[u].spell != "_Bool") || k == "enum"
    let width = MODE_WIDTHS?[name] ?? 0
    if (width == 0 || !integer) {
        refuse(b, p, at, "the attribute 'mode({name})' on this type")
        return -1
    }
    let spelled = width == 64 ? (b.tu.target.long_w == 64 ? ("long", "unsigned long") : ("long long", "unsigned long long")) : MODE_SPELLINGS?[width] ?? ("", "")
    let quals = b.quals[t]
    let moded_t = c_builtin(b, b.pool[u].is_signed ? spelled._0 : spelled._1)
    return c_qualified(b, moded_t, quals)
}

//! False with the error set when specifier list `specs` names a `mode` and declarator `d` is
//! more than a name (a pointer, an array, a function), which clang rejects.
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-mode")]
def c_mode_on_name(var b : CTypes; var p : CParser; specs, d : int) : bool {
    return true if (is_end(p, d))
    var n = specs
    while (n >= 0) {
        let node = p.ast.nodes[n]
        if (node.kind == CNode.ATTRIBUTE) {
            for (named in c_attribute_names(p, n)) {
                if (named.name == "mode") {
                    c_reject(b, p, named.tok, "a `mode` attribute on a pointer, an array or a function")
                    return false
                }
            }
        }
        n = node.next
    }
    return true
}

// the pool type specifier `at` names, a typedef name's, a `typeof` type name's, a struct's, union's
// or enum's; -1 with the error set for one the builder does not type
def private named_type(var b : CTypes; var p : CParser; at : int) : int {
    let n = p.ast.nodes[at]
    if (n.kind == CNode.SPEC_TYPEOF_TYPE) {
        return c_type_name_type(b, p, n.a)
    } elif (n.kind == CNode.SPEC_RECORD || n.kind == CNode.SPEC_ENUM) {
        let tagged = invoke(b.tag_type, b, p, at)
        if (tagged < 0) {
            refuse(b, p, n.tok, n.kind == CNode.SPEC_ENUM ? "an enum type" : "a {c_kind_name(n.op)} type")
        }
        return tagged
    }
    var named = b.typedefs?[n.a] ?? -1
    if (named < 0 && c_symbol_text(p.unit, n.a) == "__builtin_va_list") {
        return va_builtin(b)
    }
    let ahead = b.typedef_defs?[n.a] ?? int2(-1, -1)
    if (named < 0 && ahead.x >= 0 && !key_exists(b.untyped, n.a)) {
        named = c_declarator_type(b, p, c_specifier_type(b, p, p.ast.nodes[ahead.x].a), ahead.y, false)
        return named if (named >= 0 || !empty(b.err))
    }
    if (named < 0) {
        let why = b.untyped?[n.a] ?? ""
        let name = c_symbol_text(p.unit, n.a)
        refuse(b, p, n.tok, "the typedef name '{name}'", empty(why) ? "" : ": {why}")
    }
    return named
}

//! The pool type a list of declaration specifiers names; -1 with the error set for one the builder
//! does not type yet. Qualifiers, storage classes and function specifiers give no C-IR type.
[arch(at="ARCHITECTURE_TYPES.md#c-types-specifiers")]
def c_specifier_type(var b : CTypes; var p : CParser; specs : int) : int {
    var set = 0
    var named = -1
    var at = specs
    while (at >= 0) {
        let n = p.ast.nodes[at]
        if (n.kind == CNode.SPEC_KEYWORD) {
            let k = n.op
            if (k >= int(CTok.VOID) && k <= int(CTok.BOOL)) {
                set |= k == int(CTok.LONG) && (set & bit(CTok.LONG)) != 0 ? LONG_LONG : 1 << (k - int(CTok.VOID))
            } elif (k == int(CTok.COMPLEX)) {
                refuse(b, p, n.tok, "a complex type")
                return -1
            } elif (k == int(CTok.ATOMIC)) {
                refuse(b, p, n.tok, "an _Atomic type")
                return -1
            }
        } elif (n.kind == CNode.SPEC_TYPEDEF_NAME || n.kind == CNode.SPEC_TYPEOF_TYPE || n.kind == CNode.SPEC_RECORD || n.kind == CNode.SPEC_ENUM) {
            named = named_type(b, p, at)
            return -1 if (named < 0)
        } elif (n.kind == CNode.SPEC_TYPEOF_EXPR) {
            named = invoke(b.expr_type, b, p, n.a)
            return -1 if (named < 0)
        } elif (n.kind == CNode.SPEC_ALIGNAS_EXPR || n.kind == CNode.SPEC_ALIGNAS_TYPE) {
            refuse(b, p, n.tok, "an _Alignas alignment")
            return -1
        }
        at = n.next
    }
    return -1 if (!c_plain_attributes(b, p, specs, true))
    // clang ignores a `mode` in a type name
    let plain = named >= 0 ? named : builtin_type(b, set)
    let base = b.in_type_name > 0 ? plain : c_mode_type(b, p, specs, plain)
    return base < 0 ? -1 : c_qualified(b, base, qualifiers_of(p, specs))
}

// false with the error set when list `at` holds `_Atomic`
def private no_atomic(var b : CTypes; p : CParser; at : int) : bool {
    var n = at
    while (n >= 0) {
        if (p.ast.nodes[n].kind == CNode.SPEC_KEYWORD && p.ast.nodes[n].op == int(CTok.ATOMIC)) {
            refuse(b, p, p.ast.nodes[n].tok, "an _Atomic type")
            return false
        }
        n = p.ast.nodes[n].next
    }
    return true
}

//! The type a value of pool type `t` takes under the default argument promotions (C11 6.5.2.2p6):
//! an integer narrower than `int` is `int`, `float` is `double`, any other type its own, made a
//! function type's parameter, which drops its qualifiers.
def c_promoted(var b : CTypes; t : int) : int {
    assume ty = b.pool[t]
    if (ty.k == "int" && ty.w < b.tu.target.int_w) {
        return builtin_type(b, bit(CTok.INT))
    } elif (ty.k == "float" && ty.w == 32) {
        return builtin_type(b, bit(CTok.DOUBLE))
    }
    return t
}

// whether declarator `d` is at its end: none, its name, or parentheses around one
def private is_end(p : CParser; d : int) : bool {
    var at = d
    while (at >= 0 && p.ast.nodes[at].kind == CNode.D_PAREN) {
        at = p.ast.nodes[at].a
    }
    return at < 0 || p.ast.nodes[at].kind == CNode.D_NAME
}

// the value of integer constant expression node `n` (C11 6.6) as an array size or index (`what`),
// through the unit's one evaluator (`fold`, `c_exprs.das`'s); -2 with the error set for any other
// expression (a variable-length array is out of scope) and for a value below 0 or past 2^31 - 1
[arch(at="ARCHITECTURE_TYPES.md#c-types-declarators")]
def private constant_value(var b : CTypes; var p : CParser; n : int; what : string) : int {
    var v = 0l
    let folded = invoke(b.fold, b, p, n, v)
    if (!folded) {
        refuse(b, p, p.ast.nodes[n].tok, "an {what} other than an integer constant expression")
        return -2
    } elif (v < 0l || v > 2147483647l) {
        refuse(b, p, p.ast.nodes[n].tok, "an {what} below 0 or past 2^31 - 1")
        return -2
    }
    return int(v)
}

// the bytes of a UTF-8 encoding of code point `c`
def private utf8_length(c : int) : int => c < 0x80 ? 1 : c < 0x800 ? 2 : c < 0x10000 ? 3 : 4

// the bytes a run of `count` adjacent string literals from token `first` makes, its NUL included:
// each escape one byte, a universal character name its UTF-8 bytes; -2 with the error set for a
// prefixed literal
[arch(at="ARCHITECTURE_TYPES.md#c-types-arrays")]
def private string_bytes(var b : CTypes; var p : CParser; first, count : int) : int {
    var bytes = 1
    for (t in range(first, first + count)) {
        if (!starts_with(c_spelling(p.unit, t), "\"")) {
            refuse(b, p, t, "a prefixed string literal")
            return -2
        }
        peek_data(c_spelling(p.unit, t)) $(text) {
            let stop = length(text) - 1
            var i = 1
            while (i < stop) {
                var size = 1
                if (text[i] == uint8('\\')) {
                    i++
                    let ch = int(text[i])
                    if (ch == 'x') {
                        while (i + 1 < stop && is_hex(int(text[i + 1]))) {
                            i++
                        }
                    } elif (ch >= '0' && ch <= '7') {
                        var k = 1
                        while (k < 3 && i + 1 < stop && int(text[i + 1]) >= '0' && int(text[i + 1]) <= '7') {
                            i++
                            k++
                        }
                    } elif (ch == 'u' || ch == 'U') {
                        let digits = ch == 'u' ? 4 : 8
                        var code = 0
                        for (k in range(digits)) {
                            let h = int(text[i + 1 + k])
                            code = code * 16 + (is_number(h) ? h - '0' : (h | 0x20) - 'a' + 10)
                        }
                        i += digits
                        size = utf8_length(code)
                    }
                }
                bytes += size
                i++
            }
        }
    }
    return bytes
}

//! The count an unsized array of pool type `elem` takes from initializer `init` (the node after a
//! declarator's `=`, or a compound literal's list): a string literal's bytes, braced alone or not
//! for a character array; a list's count by `init_count` (`c_inits.das`); -1 for no initializer;
//! -2 with the error set for any other.
[arch(at="ARCHITECTURE_TYPES.md#c-types-arrays")]
def c_initializer_count(var b : CTypes; var p : CParser; init, elem : int) : int {
    return -1 if (init < 0)
    let n = p.ast.nodes[init]
    if (n.kind == CNode.STRING) {
        return string_bytes(b, p, n.a, n.b)
    } elif (n.kind != CNode.INIT_LIST) {
        refuse(b, p, n.tok, "an unsized array initialized by this expression")
        return -2
    }
    let first = n.a
    if (first >= 0 && p.ast.nodes[first].next < 0 && p.ast.nodes[first].a < 0 && p.ast.nodes[p.ast.nodes[first].b].kind == CNode.STRING && b.pool[elem].k == "int" && b.pool[elem].w == 8) {
        return string_bytes(b, p, p.ast.nodes[p.ast.nodes[first].b].a, p.ast.nodes[p.ast.nodes[first].b].b)
    }
    return invoke(b.init_count, b, p, init, elem)
}

//! The pool type declarator `d` gives `base`, C's inside-out reading; `adjust` makes an array or a
//! function at the end a pointer (a parameter, C11 6.7.6.3p7-8), the array never met; `init` is
//! the initializer that sizes an unsized array at the end. `old_style` holds the promoted
//! parameter types an identifier list's function type takes.
[arch(at="ARCHITECTURE_TYPES.md#c-types-declarators")]
def c_declarator_type(var b : CTypes; var p : CParser; base, d : int; adjust : bool; init : int = -1) : int {
    return base if (base < 0 || d < 0)
    let n = p.ast.nodes[d]
    if (n.kind == CNode.D_NAME) {
        return base
    } elif (n.kind == CNode.D_PAREN) {
        return -1 if (!c_plain_attributes(b, p, n.b))
        return c_declarator_type(b, p, base, n.a, adjust, init)
    } elif (n.kind == CNode.D_POINTER) {
        return -1 if (!c_plain_attributes(b, p, n.b) || !no_atomic(b, p, n.b))
        return c_declarator_type(b, p, c_qualified(b, pointer(b, base), qualifiers_of(p, n.b)), n.a, adjust, init)
    } elif (n.kind == CNode.D_ARRAY) {
        let last = is_end(p, n.a)
        if (last && adjust) {
            return -1 if (!no_atomic(b, p, n.c))
            return c_qualified(b, pointer(b, base), qualifiers_of(p, n.c))
        }
        if (n.op == 2) {
            refuse(b, p, n.tok, "a variable-length array")
            return -1
        }
        let count = n.b >= 0 ? constant_value(b, p, n.b, "array size") : last ? c_initializer_count(b, p, init, base) : -1
        return -1 if (count == -2)
        return c_declarator_type(b, p, array_of(b, base, count), n.a, adjust, init)
    }
    var params : array<int>
    if (n.op == 2) {
        params := b.old_style
    }
    var param = n.op == 2 || c_is_void_list(b, p, n.b) ? -1 : n.b
    while (param >= 0) {
        let pt = c_param_type(b, p, param)
        return -1 if (pt < 0)
        params |> push(pt)
        param = p.ast.nodes[param].next
    }
    let f = function_of(b, base, params, n.op == 1)
    if (is_end(p, n.a) && adjust) {
        return pointer(b, f)
    }
    return c_declarator_type(b, p, f, n.a, adjust, init)
}

//! Whether parameter list `param` is `(void)`: one parameter, no declarator, `void` alone - the
//! keyword or a typedef name of it - with qualifiers aside.
def c_is_void_list(b : CTypes; p : CParser; param : int) : bool {
    return false if (param < 0 || p.ast.nodes[param].next >= 0 || p.ast.nodes[param].b >= 0)
    var found = false
    var at = p.ast.nodes[param].a
    while (at >= 0) {
        let n = p.ast.nodes[at]
        if (n.kind == CNode.SPEC_KEYWORD && n.op == int(CTok.VOID)) {
            found = true
        } elif (n.kind == CNode.SPEC_TYPEDEF_NAME) {
            let named = b.typedefs?[n.a] ?? -1
            return false if (named < 0 || b.pool[b.unqualified[named]].k != "void")
            found = true
        } elif (n.kind != CNode.SPEC_KEYWORD || n.op < int(CTok.CONST) || n.op > int(CTok.RESTRICT)) {
            return false
        }
        at = n.next
    }
    return found
}

// a typedef's array or function type, which a parameter declared with no declarator of its own
// adjusts too; the array's element is the pointer's target, the array itself never used
def private adjusted_base(var b : CTypes; base : int) : int {
    return base if (base < 0)
    let k = b.pool[base].k
    if (k == "array") {
        return pointer(b, b.pool[base].elem)
    }
    return k == "func" ? pointer(b, base) : base
}

//! The adjusted pool type that specifiers `specs` and declarator `d` give a parameter.
def c_parameter_type(var b : CTypes; var p : CParser; specs, d : int) : int {
    return -1 if (!c_mode_on_name(b, p, specs, d))
    let base = c_specifier_type(b, p, specs)
    return c_declarator_type(b, p, is_end(p, d) ? adjusted_base(b, base) : base, d, true)
}

//! The adjusted pool type of parameter node `param`: an array or a function is a pointer.
def c_param_type(var b : CTypes; var p : CParser; param : int) : int {
    let n = p.ast.nodes[param]
    return -1 if (!c_plain_attributes(b, p, n.c))
    return c_parameter_type(b, p, n.a, n.b)
}

//! The pool type of type-name node `t` (C11 6.7.7).
def c_type_name_type(var b : CTypes; var p : CParser; t : int) : int {
    b.in_type_name++
    let base = c_specifier_type(b, p, p.ast.nodes[t].a)
    let typed = c_declarator_type(b, p, base, p.ast.nodes[t].b, false)
    b.in_type_name--
    return typed
}

//! Bind typedef name `sym` to pool type `t` in the innermost scope, with what an `aligned` typedef
//! makes of `t` (`c_typedef_alignment`; `x` 0 for none).
def c_types_bind(var b : CTypes; sym, t : int; aligns : int2 = int2(0, 0)) {
    b.undo |> push((sym = sym, was = b.typedefs?[sym] ?? -1, was_aligns = b.typedef_aligns?[sym] ?? int2(0, 0)))
    b.typedefs[sym] = t
    set_aligns(b, sym, aligns)
}

// typedef name `sym`'s `c_typedef_alignment` answer set to `aligns`, none when its `x` is 0
def private set_aligns(var b : CTypes; sym : int; aligns : int2) {
    if (aligns.x > 0) {
        b.typedef_aligns[sym] = aligns
    } else {
        b.typedef_aligns |> erase(sym)
    }
}

//! Open a scope of typedef names.
def c_types_scope_open(var b : CTypes) {
    b.marks |> push(length(b.undo))
    b.tag_marks |> push(length(b.tag_undo))
}

//! Bind tag `sym` to pool record or enum `t` in the innermost scope.
def c_types_bind_tag(var b : CTypes; sym, t : int) {
    b.tag_undo |> push((sym = sym, was = b.tags?[sym] ?? -1))
    b.tags[sym] = t
}

//! The pool type typedef name `sym` names when the innermost scope binds it, -1 when no scope or
//! only an outer one does.
def c_typedef_in_scope(b : CTypes; sym : int) : int {
    if (!empty(b.marks)) {
        let bound = [for (at in range(b.marks[length(b.marks) - 1], length(b.undo))); at; where b.undo[at].sym == sym]
        return -1 if (empty(bound))
    }
    return b.typedefs?[sym] ?? -1
}

//! Whether tag `sym` is bound in the innermost scope, not an outer one.
def c_tag_in_scope(b : CTypes; sym : int) : bool {
    return key_exists(b.tags, sym) if (empty(b.tag_marks))
    for (at in range(b.tag_marks[length(b.tag_marks) - 1], length(b.tag_undo))) {
        return true if (b.tag_undo[at].sym == sym)
    }
    return false
}

//! Close the innermost scope of typedef names: its bindings are undone.
def c_types_scope_close(var b : CTypes) {
    let mark = b.marks[length(b.marks) - 1]
    b.marks |> pop()
    var at = length(b.undo) - 1
    while (at >= mark) {
        let entry = b.undo[at]
        if (entry.was < 0) {
            b.typedefs |> erase(entry.sym)
        } else {
            b.typedefs[entry.sym] = entry.was
        }
        set_aligns(b, entry.sym, entry.was_aligns)
        at--
    }
    b.undo |> resize(mark)
    let tag_mark = b.tag_marks[length(b.tag_marks) - 1]
    b.tag_marks |> pop()
    var tat = length(b.tag_undo) - 1
    while (tat >= tag_mark) {
        let entry = b.tag_undo[tat]
        if (entry.was < 0) {
            b.tags |> erase(entry.sym)
        } else {
            b.tags[entry.sym] = entry.was
        }
        tat--
    }
    b.tag_undo |> resize(tag_mark)
}

//! `blk` run where the walk stands with the file scope's typedef names, tags and identifiers alone
//! in view, every block's and prototype's bindings set aside and put back after: a record whose one
//! file-scope definition a use in a block reached is built in the scope of its definition.
def c_in_file_scope(var b : CTypes; blk : block<(var b : CTypes) : void>) {
    var typedefs_now, tags_now : table<int; int>
    var aligns_now : table<int; int2>
    var ids_now : table<int; CId>
    var ids_had : table<int; bool>
    if (!empty(b.marks)) {
        var at = length(b.undo) - 1
        while (at >= b.marks[0]) {
            let entry = b.undo[at]
            if (!key_exists(typedefs_now, entry.sym)) {
                typedefs_now[entry.sym] = b.typedefs?[entry.sym] ?? -1
                aligns_now[entry.sym] = b.typedef_aligns?[entry.sym] ?? int2(0, 0)
            }
            if (entry.was < 0) {
                b.typedefs |> erase(entry.sym)
            } else {
                b.typedefs[entry.sym] = entry.was
            }
            set_aligns(b, entry.sym, entry.was_aligns)
            at--
        }
    }
    if (!empty(b.tag_marks)) {
        var at = length(b.tag_undo) - 1
        while (at >= b.tag_marks[0]) {
            let entry = b.tag_undo[at]
            if (!key_exists(tags_now, entry.sym)) {
                tags_now[entry.sym] = b.tags?[entry.sym] ?? -1
            }
            if (entry.was < 0) {
                b.tags |> erase(entry.sym)
            } else {
                b.tags[entry.sym] = entry.was
            }
            at--
        }
    }
    if (!empty(b.id_marks)) {
        var at = length(b.id_undo) - 1
        while (at >= b.id_marks[0]) {
            let entry = b.id_undo[at]
            if (!key_exists(ids_had, entry.sym)) {
                ids_had[entry.sym] = key_exists(b.ids, entry.sym)
                ids_now[entry.sym] = b.ids?[entry.sym] ?? CId()
            }
            if (entry.had) {
                b.ids[entry.sym] = entry.was
            } else {
                b.ids |> erase(entry.sym)
            }
            at--
        }
    }
    invoke(blk, b)
    for (sym, t in keys(typedefs_now), values(typedefs_now)) {
        if (t < 0) {
            b.typedefs |> erase(sym)
        } else {
            b.typedefs[sym] = t
        }
        set_aligns(b, sym, aligns_now?[sym] ?? int2(0, 0))
    }
    for (sym, t in keys(tags_now), values(tags_now)) {
        if (t < 0) {
            b.tags |> erase(sym)
        } else {
            b.tags[sym] = t
        }
    }
    for (sym, had in keys(ids_had), values(ids_had)) {
        if (had) {
            b.ids[sym] = ids_now?[sym] ?? CId()
        } else {
            b.ids |> erase(sym)
        }
    }
}

//! Whether specifier list `specs` holds `typedef`.
def c_declares_typedef(p : CParser; specs : int) : bool {
    var at = specs
    while (at >= 0) {
        return true if (p.ast.nodes[at].kind == CNode.SPEC_KEYWORD && p.ast.nodes[at].op == int(CTok.TYPEDEF))
        at = p.ast.nodes[at].next
    }
    return false
}

//! The `typedef` entry `t` interned by its name: one entry per name, whatever type a later
//! typedef of the name gives it.
def c_types_intern_typedef(var b : CTypes; var t : CirType) : int => intern(b, "typedef:{t.name}", t)

//! Pool type `t` of declarator `d`, an array of unknown size a typedef names, sized by initializer
//! `init` as one the declarator spells is (`c_declarator_type`): the declarator is the name alone.
[arch(at="ARCHITECTURE_TYPES.md#c-types-arrays")]
def c_sized_by_initializer(var b : CTypes; var p : CParser; t, d, init : int) : int {
    return t if (t < 0 || init < 0 || !is_end(p, d))
    let u = b.unqualified[t]
    return t if (b.pool[u].k != "array" || b.pool[u].count >= 0)
    let count = c_initializer_count(b, p, init, b.pool[u].elem)
    return count == -2 ? -1 : array_of(b, b.pool[u].elem, count)
}

// whether specifier list `specs` holds keyword `k`
def private has_keyword(p : CParser; specs : int; k : CTok) : bool {
    var at = specs
    while (at >= 0) {
        return true if (p.ast.nodes[at].kind == CNode.SPEC_KEYWORD && p.ast.nodes[at].op == int(k))
        at = p.ast.nodes[at].next
    }
    return false
}

// whether declarator `d` with initializer `init` gives its array a size: one written in its
// outermost array, or an initializer
def private gives_size(p : CParser; d, init : int) : bool {
    return true if (init >= 0)
    var at = d
    while (at >= 0 && p.ast.nodes[at].kind == CNode.D_PAREN) {
        at = p.ast.nodes[at].a
    }
    return at >= 0 && p.ast.nodes[at].kind == CNode.D_ARRAY && p.ast.nodes[at].b >= 0
}

//! The pool type of a file-scope declaration with no initializer and no `extern` (a tentative
//! definition, C11 6.9.2) of pool type `t`, init-declarator `id` declaring `sym`: an array of
//! unknown size is completed to one element at the unit's end, as clang does for the last such
//! definition, unless a later definition of the name follows; -1 with the error set when a later
//! `extern` declaration sizes it.
[arch(at="ARCHITECTURE_TYPES.md#c-types-arrays")]
def c_tentative(var b : CTypes; p : CParser; t, sym, id : int) : int {
    let u = b.unqualified[t]
    return t if (b.pool[u].k != "array" || b.pool[u].count >= 0)
    var after = false
    var decl = b.unit_items
    while (decl >= 0) {
        let dn = p.ast.nodes[decl]
        var other = dn.kind == CNode.DECL ? dn.b : -1
        while (other >= 0) {
            if (after && c_declarator_name(p.ast, p.ast.nodes[other].a) == sym) {
                let sized = gives_size(p, p.ast.nodes[other].a, p.ast.nodes[other].b)
                if (!has_keyword(p, dn.a, CTok.EXTERN)) {
                    return t
                } elif (sized) {
                    refuse(b, p, p.ast.nodes[id].tok, "an array of unknown size defined tentatively and sized by a later extern declaration", " (its completion waits for the Aggregates phase)")
                    return -1
                }
            }
            after = after || other == id
            other = p.ast.nodes[other].next
        }
        decl = dn.next
    }
    return array_of(b, b.pool[u].elem, 1)
}

//! Whether function declarator `f` declares a prototype: a parameter list, `(void)` included; an
//! empty `()` and an identifier list do not.
def c_has_prototype(p : CParser; f : int) : bool => f >= 0 && (p.ast.nodes[f].b >= 0 || p.ast.nodes[f].op == 1) && p.ast.nodes[f].op != 2

// the qualifiers of an object of pool type `t`: its own, or an array's element's
def private object_quals(b : CTypes; t : int) : int {
    let u = b.unqualified[t]
    return b.pool[u].k == "array" ? object_quals(b, b.pool[u].elem) : b.quals[t]
}

//! The pool type a declaration of `sym` with pool type `t` (function declarator `f`, -1 for none)
//! has after the declarations of the name before it (C11 6.2.7p4, the composite type): a function
//! declared with no prototype keeps the earlier prototype, a prototype or an old-style definition
//! after a declaration with none keeps its own type (Dumper A's), an array of unknown size the
//! earlier size; any other pair of different types is refused at token `tok`, as its composite waits for
//! the Aggregates phase. A function only the own headers declared before is the header's type.
[arch(at="ARCHITECTURE_TYPES.md#c-types-redeclarations")]
def c_linked(var b : CTypes; var p : CParser; t, sym, f, tok : int) : int {
    var prev = b.prior?[sym] ?? -1
    var prev_proto = b.prototyped?[sym] ?? false
    let u = b.unqualified[t]
    if (prev < 0 && b.pool[u].k == "func" && key_exists(b.library_functions, sym)) {
        let lib = b.library_functions?[sym] ?? int2(-1, -1)
        let lib_base = c_specifier_type(b, p, p.ast.nodes[lib.x].a)
        prev = c_declarator_type(b, p, lib_base, p.ast.nodes[lib.y].a, false)
        prev_proto = c_has_prototype(p, c_name_function(p.ast, p.ast.nodes[lib.y].a))
    }
    if (prev >= 0 && b.pool[u].k != "func" && object_quals(b, prev) != object_quals(b, t)) {
        c_reject(b, p, tok, "a redeclaration of '{c_symbol_text(p.unit, sym)}' with other qualifiers")
        return -1
    }
    let proto = c_has_prototype(p, f)
    let old_style = f >= 0 && p.ast.nodes[f].op == 2
    var result = t
    if (prev >= 0 && b.unqualified[prev] != u) {
        assume a = b.pool[b.unqualified[prev]]
        assume n = b.pool[u]
        let functions = a.k == "func" && n.k == "func" && b.unqualified[a.ret] == b.unqualified[n.ret]
        let arrays = a.k == "array" && n.k == "array" && b.unqualified[a.elem] == b.unqualified[n.elem]
        if ((functions && !proto && prev_proto) || (arrays && n.count < 0)) {
            result = prev
        } elif (!(functions && (proto || old_style) && !prev_proto) && !(arrays && a.count < 0)) {
            refuse(b, p, tok, "a redeclaration of '{c_symbol_text(p.unit, sym)}' whose type differs from the earlier one's", " (its composite type waits for the Aggregates phase)")
            return -1
        }
    }
    b.prior[sym] = result
    b.prototyped[sym] = proto || prev_proto
    return result
}

