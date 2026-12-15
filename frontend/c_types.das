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
require c_floats public

//! What an identifier names where the walk stands: a variable or a function, its declared pool
//! type, the parameter types an old-style definition's calls convert to, and whether its
//! declaration has a prototype.
//! Where a declarator being typed stands, for the error clang raises there at an array size no
//! integer constant expression gives (`CTypes.size_site`): none where a variable-length array may
//! stand, which the builder refuses as the spec leaves it out (spec: docs/very-detailed-plan.md:33).
enum CSizeSite {
    TAKES_VLA
    FILE_SCOPE
    FILE_TYPEDEF
    EXTERN_BLOCK
    STATIC_BLOCK
    FIELD
    STATIC_INIT
    COMPOUND_LITERAL
}

//! A pointer value as clang's evaluator folds it (`ARCHITECTURE_CONSTS.md#c-consts-pointer-values`).
struct CPointerValue {
    state : int = -1        //!< 1 null, 0 into the object `base` names, -1 a value the evaluator does not fold
    base : string           //!< the object's identity: its C-IR name, or a string literal's node
    offset : int64          //!< bytes past the object's start
    t : int = -1            //!< the object's pool type
    at : int2 = int2(-1, -1) //!< the object's `CId.fold_at` and `CId.init_at`
    bytes : array<uint8>    //!< a string literal's bytes
}

//! What clang's evaluator reads of a `const` aggregate or pointer, by the path of positions from
//! the object (`/1/0`, "" for the object): each scalar item's folded value, each pointer item's
//! value, the items that do not fold, each union's initialized member; a pointer's value and whether
//! it is discarded without a side effect. An item the initializer leaves out is 0, a null pointer.
struct CConstInit {
    leaves : table<string; CFloatValue>
    pointers : table<string; CPointerValue>
    opaque : table<string>
    unions : table<string; int>
    ptr : CPointerValue = CPointerValue()
    discards : bool
}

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
    fold_at : int = -1  //!< a `const` arithmetic object's value clang's evaluator folds: its index in `CTypes.const_folds`; -1 for none
    init_at : int = -1  //!< a `const` aggregate's or pointer's initializer clang's evaluator reads: its index in `CTypes.const_inits`; -1 for none
    aligned_at : int = -1   //!< an object its `aligned` places past what das places it at (`object_alignment_refusal`): the token it is refused at once the unit takes its address; -1 for none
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
//! spells it under the dialect. `pool` holds the types the builder has met by
//! the same structural key, a qualified type apart from its unqualified one, a typedef name's or a
//! `typeof`'s entry apart from its canonical type (`c_sugared`); `c_types_use` interns a pool
//! type's canonical type into the table, qualifiers dropped, its parts first.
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
    unqualified : array<int>        //!< per pool type, its canonical type without qualifiers: every part canonical, no typedef or `typeof` entry
    sugar_of : array<int>           //!< per pool type, the typedef name's symbol of a typedef entry, `C_SUGAR_TYPEOF` for a `typeof` entry, -1 for any other
    written : array<int>            //!< per pool type, the type a typedef or `typeof` entry names or a qualified type qualifies, as written; -1 for any other
    spelled_over : array<int>       //!< per pool type, the typedef entry a qualifier is written over where `written` does not keep it (`c_spelled_qualified`); -1 for any other
    spelled_quals : array<int>      //!< per pool type with a `spelled_over`, the qualifiers written over that typedef name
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
    case_ranges : array<tuple<lo : int64; hi : int64; tok : int>>  //!< the GNU case ranges of the innermost switch read so far, each end converted to its type, and the token its first value starts at
    switch_t : int = -1             //!< the promoted pool type of the innermost switch's controlling expression
    fp : CFpOptions                 //!< the floating-point options in force where the builder reads (`c_fp_at`)
    no_address_refs : table<uint64; bool>   //!< per reference node built (by its address), whether it names an automatic or thread-local object
    library_read : bool                     //!< a declaration of an own header has been read: a libc header of its name may declare more than it
    in_body : bool                          //!< a function's body is typed; outside one the builder is at file scope, a definition's parameter sizes too
    pending : table<int>                    //!< the names a declarator being typed declares after the point read: a function's own and its parameters', out of scope until their declarator ends
    automatic_refs : table<uint64; bool>    //!< per reference node built (by its address), whether it names a parameter or a block's automatic object
    expr_toks : table<uint64; int>          //!< per expression node built from the source (by its address), the token clang places a diagnostic about it at
    expr_starts : table<uint64; int>        //!< per expression node built from the source (by its address), its first token, an enclosing parenthesis's included
    cast_types : table<uint64; int>         //!< per explicit cast node built (by its address), its type name's type unqualified, the typedef name kept (`typeof` reads it)
    literal_refusals : table<uint64; tuple<what : string; place : string>> //!< per compound literal node built (by its address) that das places short of its alignment, the refusal and its place, given where its address escapes
    unevaluated : int                       //!< the depth of `sizeof`, `_Alignof` and `typeof` operands being typed, which place no object a run observes
    float_spellings : table<uint64; tuple<v : string; digits : string; mode : int; tok : int>> //!< per floating literal node built (by its address), its value text, its digits, the rounding direction it was read in and its token
    const_folds : array<CFloatValue>        //!< the folded values of `const` arithmetic objects (`CId.fold_at`)
    ref_folds : table<uint64; tuple<at : int; name : string>> //!< per reference node built (by its address), the folded value of the `const` object it names and that object's C-IR name
    read_folds : table<int; int64>          //!< the `CId.fold_at` of each automatic `const` scalar whose storage holds its initializer's run-time value and whose direct reads are the fold, an integer one's value
    fn_constrained : bool                   //!< the function being built computes in constrained floating point as a whole (`c_fp_constrained`)
    const_inits : array<CConstInit>         //!< what clang's evaluator reads of `const` aggregates and pointers (`CId.init_at`)
    ref_inits : table<uint64; tuple<at : int; name : string>> //!< per reference node built (by its address), the initializer of the `const` aggregate or pointer it names and that object's C-IR name
    linked_folds : table<string; int2>      //!< per C-IR name of a `const` object of static storage, its `CId.fold_at` and `CId.init_at`, which a redeclaration takes
    vla_sizes : bool                        //!< a block's automatic object or typedef is declared: an array size no integer constant expression gives is a variable-length array, never folded
    tu_prefix : string              //!< the unit's file stem as an identifier, a file static's prefix
    linkage_names : table<string; string>   //!< a name with internal linkage to its C-IR name
    external_names : table<string>          //!< a name declared with external linkage
    program_dir : string                    //!< the program root, `/` last; "" for none: every file but the own headers'
    in_program_of : table<int; bool>        //!< per file name of the unit, whether its declarations are the program's
    file_scope_names : table<string>        //!< every name declared at file scope or by a block-scope `extern` or prototype
    defined_names : table<string>           //!< every name the unit defines at file scope: a function with a body, an object not `extern` or initialized
    overloadable_at : table<int; int>       //!< per file-scope name declared `overloadable`, the token of the first such attribute
    alignof_read : table<int>               //!< the names an `__alignof__` or `_Alignof` of the unit takes as its operand
    alignof_expression : bool               //!< whether an `__alignof__` or `_Alignof` of the unit takes an expression other than a name
    aliased_names : table<string>           //!< the names a file-scope declaration carrying `weakref` declares
    alias_targets : table<string; string>   //!< per name a file-scope declaration carrying `alias` declares, the target its string names
    references : table<string; int>         //!< per name an `alias` or `weakref` converts on, the attribute's token, refused where the program uses the name
    aligned_refs : table<uint64; int>       //!< per reference node built (by its address) to an automatic object `CId.aligned_at` marks, that token
    aligned_names : table<int; string>      //!< per token `CId.aligned_at` holds, the refusal `object_alignment_refusal` gives the object
    aligned_objects : table<string; int>    //!< per C-IR name of an object of static storage any declaration before its definition places past what das places it at, the token it is refused at
    startup_sections : table<string; int>   //!< per file-scope name the C runtime calls through at startup or exit by its section, the token it is refused at: the `section`'s, or the name a `#pragma clang section` placed
    used_names : table<string>              //!< the file-scope names a declaration marks `used`
    explicit_sections : table<string>       //!< the file-scope names a declaration gives a `section` attribute
    pragma_placed : table<int; string>      //!< per name token `startup_sections` holds for a `#pragma clang section`, the section it names
    pragma_kinds : table<string; tuple<at : int; section : string>> //!< per `<name>\n<kind>` of a file-scope object, the first tentative or real definition's `#pragma clang section` of that kind: its name token and the section
    pragma_defined : table<string>          //!< the file-scope objects a real definition the pragma sections were read at defined
    definitions : table<string; int>        //!< per file-scope name, what its declarations so far made (`DEFINES_*`)
    hoisted_names : table<string>           //!< the names of the statics hoisted so far
    fn_all_locals : table<string>           //!< the parameter and variable names of the function being read, renames included
    fn_extern_names : table<string>         //!< the names its block-scope `extern` declarations and prototypes declare
    fn_name : string                        //!< the C name of the function being read
    fn_def : int = -1                       //!< the node of the function definition being read
    fn_type : int = -1                      //!< its pool function type
    fn_params : array<int>                  //!< its parameters' pool types as declared, qualifiers kept; -1 for an unnamed one
    fold : function<(var b : CTypes; var p : CParser; n : int; var v : int64&) : bool> //!< an integer constant expression's value; null for none
    prior : table<int; int>         //!< an ordinary name declared at file scope, or `extern`, to its (composite) pool type
    prototyped : table<int; bool>   //!< such a name whose function type has a prototype
    library_functions : table<int; int2>    //!< a function the own headers declare: its declaration and init-declarator
    library_results : table<int; int>       //!< a C library function the unit redeclares with another integer result, to the library's result type
    library_unprototyped : table<int>       //!< such a function whose redeclaration has no prototype
    library_wrappers : table<int; string>   //!< such a function whose value the unit takes, to the C-IR name of its wrapper (`library_wrapped`)
    paren_callee : int = -1                 //!< the token of the name a call's parenthesized callee wraps (`(f)(1)`), whose reference names the function, not its value's wrapper; -1 outside one
    unit_items : int                //!< the unit's first external declaration
    fold_type : function<(var b : CTypes; var p : CParser; n : int; var v : int64&; var t : int&) : bool> //!< the same with the expression's pool type, unqualified; null for none
    tag_type : function<(var b : CTypes; var p : CParser; n : int) : int> //!< a struct, union or enum specifier's pool type (`c_records.das`); null for none
    init_count : function<(var b : CTypes; var p : CParser; init, elem : int) : int> //!< the count an unsized array takes from an initializer list (`c_inits.das`); null for none
    init_static : bool                      //!< a static object's initializer is being read, where a flexible array member takes a value
    compound_literal : function<(var b : CTypes; var p : CParser; n : int) : CirExpr?> //!< a compound literal's C-IR (`c_inits.das`); null for none
    expr_type : function<(var b : CTypes; var p : CParser; n : int) : int> //!< the pool type of an expression, which no conversion reaches (`typeof`); -1 with the error set
    constant_expr : function<(var b : CTypes; var p : CParser; n : int) : CirExpr?> //!< an `offsetof`, an alignment, a type trait or a `__builtin_constant_p` call's C-IR (`c_consts.das`); null for none
    statement_value : function<(var b : CTypes; var p : CParser; n : int) : bool> //!< a statement expression's compound statement built for the errors clang raises in it (`c_ir.das`), as the expression's value is not typed yet; null for none
    opaque : table<int; COpaque>            //!< the records Dumper A writes as an opaque one (a `va_list`, glibc's `jmp_buf`): what the table holds for each
    va_record : int                         //!< the opaque `va_list` record, -1 until the unit names `__builtin_va_list`
    va_sugar : int                          //!< msvc's `__builtin_va_list` entry over `char *` (`C_SUGAR_VA_LIST`), -1 under linux or until the unit names it
    jmp_record : int                        //!< the opaque `jmp_buf` record glibc's `struct __jmp_buf_tag` is, -1 until it is built
    fn_variadic : bool                      //!< the function being read takes `...`
    aligned_spelled : int                   //!< 1 when the unit spells an `aligned` attribute or `_Alignas`, 0 when not, -1 before the unit is scanned
    tags : table<int; int>                  //!< a tag's symbol to its pool record or enum type
    tag_undo : array<tuple<sym : int; was : int>>   //!< the tag bindings a block's end restores
    tag_marks : array<int>
    untyped_tags : table<int; string>       //!< a tag an own header defines that the builder does not type, and why
    defined_tags : table<string; bool>      //!< every `<kind> <tag>` a definition has named so far, in any scope
    tag_names_of : table<int; string>       //!< a record or enum specifier with a body to the name it takes (`c_tag_names`)
    typedef_defs : table<int; int2>         //!< a typedef name's one file-scope declaration (declaration, declarator), which a record built at an earlier use reads
    attribute_argument : bool               //!< an attribute's argument is typed: a name no declaration binds is clang's undeclared identifier
    unavailable : table<int; string>        //!< per name a declaration other than a block's automatic or `static` object marks `unavailable`, its message (`: ` and the text, or "")
    unavailable_locals : table<int; string> //!< the same for the automatic and `static` objects of the function being built
    in_unavailable : bool                   //!< the function being built is itself `unavailable`: its uses of such names are no error
    variable_sizes : bool                   //!< a loop-hint count is typed: an array size no integer constant expression gives an array of `C_VARIABLE_COUNT` elements
    size_site : CSizeSite                   //!< where the declarator being typed stands (`c_size_site`)
    size_site_tok : int                     //!< that site's token: the declarator's name, or a static initializer's first token
    folds_consts : bool                     //!< an array size is folded as GNU's extension folds it: a `const` integer object and a comma read as constants
    folds_automatic : bool                  //!< an automatic object's initializer is judged and folded: clang's evaluator folds a comma whose left operand it discards and a read of a compound literal's scalar item, member or element there (`c_fold_float`, `c_literal_read`)
    folds_saturated : bool                  //!< a conversion of a floating value an integer type does not hold folds clamped to its range, as clang's evaluator folds an automatic `const` scalar's initializer (`c_reads_fold`)
    in_array_size : int                     //!< array sizes being typed: a type name inside one at a size site taking no variable-length array is a variable-length type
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
    mode_applied : bool                     //!< the specifiers being typed belong to a declaration whose reader applies their `mode` (`c_moded`)
    next_tag : int                          //!< the identity the next record or enum takes
    err : string
    rejected : bool                         //!< `err` is an error clang raises (`c_reject`, `c_clang_error`), no refusal of ours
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
    sites : int
    site_call : array<int>                  //!< per site id handed out, the call whose run took it
    unknown : table<int; bool>              //!< per call asked, whether Dumper A knows no leaves of its expansion
    undefined_outer : table<int>            //!< the outermost calls a function-like call written outside every body names a macro the unit's end leaves undefined in
    repeated : table<int>                   //!< the calls a node took no mark of, its marks naming their macro already: their copies are none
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

// the pool and its parallel arrays emptied
def private clear_pool(var b : CTypes) {
    b.pool |> clear()
    b.pool_index |> clear()
    b.used |> clear()
    b.quals |> clear()
    b.unqualified |> clear()
    b.sugar_of |> clear()
    b.written |> clear()
    b.spelled_over |> clear()
    b.spelled_quals |> clear()
}

// clear the tables `b` keeps per expression node built, keyed by the node's address
def private clear_node_tables(var b : CTypes) {
    b.no_address_refs |> clear()
    b.automatic_refs |> clear()
    b.expr_toks |> clear()
    b.expr_starts |> clear()
    b.cast_types |> clear()
    b.literal_refusals |> clear()
    b.unevaluated = 0
}

//! Open the builder over the dialect `target`, with an empty table; a declaration in a file whose
//! line-marker name starts with `library_dir`, the own libc headers' folder, adds no type, as
//! Dumper A dumps none of them ("" for none).
def c_types_open(var b : CTypes; target : CirTarget; library_dir : string) {
    b.tu.target = target
    b.library_dir = library_dir
    b.tu.types |> clear()
    b.index |> clear()
    clear_pool(b)
    b.typedefs |> clear()
    clear_node_tables(b)
    b.library_read = false
    b.pending |> clear()
    b.float_spellings |> clear()
    b.const_folds |> clear()
    b.ref_folds |> clear()
    b.read_folds |> clear()
    b.const_inits |> clear()
    b.ref_inits |> clear()
    b.linked_folds |> clear()
    b.switch_t = -1
    b.typedef_aligns |> clear()
    b.untyped |> clear()
    b.unavailable |> clear()
    b.unavailable_locals |> clear()
    b.in_unavailable = false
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
    b.mode_applied = false
    b.next_tag = 0
    b.prior |> clear()
    b.prototyped |> clear()
    b.library_functions |> clear()
    b.library_results |> clear()
    b.library_unprototyped |> clear()
    b.library_wrappers |> clear()
    b.unit_items = -1
    b.aligned_spelled = -1
    b.opaque |> clear()
    b.va_record = -1
    b.va_sugar = -1
    b.jmp_record = -1
    b.fn_variadic = false
    b.alignof_read |> clear()
    b.alignof_expression = false
    b.aliased_names |> clear()
    b.alias_targets |> clear()
    b.references |> clear()
    b.startup_sections |> clear()
    b.used_names |> clear()
    b.explicit_sections |> clear()
    b.pragma_placed |> clear()
    b.pragma_kinds |> clear()
    b.pragma_defined |> clear()
    b.aligned_refs |> clear()
    b.aligned_names |> clear()
    b.aligned_objects |> clear()
    b.definitions |> clear()
    b.err = ""
    b.rejected = false
}

//! The error, at token `tok`: a construct clang rejects (`what` is invalid C there), so the unit
//! has no C-IR, as Dumper A's clang gives it none; no rejection follows another error.
def c_reject(var b : CTypes; p : CParser; tok : int; what : string) {
    b.err = "{c_where(p.unit, tok)}: {what} is invalid C, which clang rejects"
    b.rejected = true
}

//! The first error, at `place` (`file:line:col`): clang's error `what`, in clang's words.
def c_clang_error(var b : CTypes; place, what : string) {
    if (empty(b.err)) {
        b.err = "{place}: {what}"
        b.rejected = true
    }
}

//! Open a scope of identifiers: what `c_ir_bind` binds in it `c_ir_close` undoes.
def c_ir_open(var b : CTypes) {
    b.id_marks |> push(length(b.id_undo))
}

//! Close the innermost scope of identifiers: its bindings are undone.
def c_ir_close(var b : CTypes) {
    let mark = b.id_marks[length(b.id_marks) - 1]
    b.id_marks |> pop()
    var at = length(b.id_undo) - 1
    while (at >= mark) {
        let entry = b.id_undo[at]
        if (entry.had) {
            b.ids[entry.sym] = entry.was
        } else {
            b.ids |> erase(entry.sym)
        }
        at--
    }
    b.id_undo |> resize(mark)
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
    refuse_where(b, c_where(p.unit, tok), what, why)
}

//! The first error, at `place` (`file:line:col`): a construct the builder does not type yet.
def c_refuse_where(var b : CTypes; place, what : string) {
    refuse_where(b, place, what, "")
}

def private refuse_where(var b : CTypes; place, what, why : string) {
    if (empty(b.err)) {
        b.err = "{place}: {what} is not typed yet{why}"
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

// pool type `t`: the index it has, or the next one; a pointer, an array or a function a part of
// which is no canonical type is its own entry, its `unqualified` the one of the canonical parts
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-sugar")]
def private pooled(var b : CTypes; var t : CirType) : int {
    let key = c_type_key(t)
    let known = b.pool_index?[key] ?? -1
    return known if (known >= 0)
    let canonical = canonical_parts(b, t)
    let idx = length(b.pool)
    b.pool |> emplace(t)
    b.pool_index[key] = idx
    push_entry(b, 0, canonical >= 0 ? canonical : idx, -1, -1)
    return idx
}

// the parallel arrays' slots of the pool type just added
def private push_entry(var b : CTypes; quals, unqualified, sugar_of, written : int) {
    b.quals |> push(quals)
    b.used |> push(-1)
    b.unqualified |> push(unqualified)
    b.sugar_of |> push(sugar_of)
    b.written |> push(written)
    b.spelled_over |> push(-1)
    b.spelled_quals |> push(0)
}

// the pool type of composite `t` with each part canonical; -1 when every part already is
def private canonical_parts(var b : CTypes; t : CirType) : int {
    var c := t
    var changed = false
    if (t.k == "ptr") {
        c.to = c_canonical(b, t.to)
        changed = c.to != t.to
    } elif (t.k == "array") {
        c.elem = c_canonical(b, t.elem)
        changed = c.elem != t.elem
    } elif (t.k == "func") {
        c.ret = c_canonical(b, t.ret)
        changed = c.ret != t.ret
        for (i in range(length(t.params))) {
            c.params[i] = c_canonical(b, t.params[i])
            changed = changed || c.params[i] != t.params[i]
        }
    }
    return changed ? pooled(b, c) : -1
}

//! The `sugar_of` of a `typeof` entry.
let C_SUGAR_TYPEOF = -2

//! The `sugar_of` of msvc's `__builtin_va_list` entry.
let C_SUGAR_VA_LIST = -4

//! The pool entry naming pool type `to` by the typedef name of symbol `sugar`, or by a `typeof` for
//! `C_SUGAR_TYPEOF`: a copy of `to`'s type with `to`'s qualifiers, its `unqualified` `to`'s, so
//! every identity test through `unqualified` takes it for `to`; one entry per name and type.
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-sugar")]
def c_sugared(var b : CTypes; sugar, to : int) : int {
    return to if (to < 0)
    let key = sugar == C_SUGAR_TYPEOF ? "typeof:{to}" : "td:{sugar}:{to}"
    let known = b.pool_index?[key] ?? -1
    return known if (known >= 0)
    let idx = length(b.pool)
    var copy := b.pool[to]
    b.pool |> emplace(copy)
    b.pool_index[key] = idx
    push_entry(b, b.quals[to], b.unqualified[to], sugar, to)
    return idx
}

//! Whether pool types `a` and `t` are one type, clang's `hasSameType`: one canonical type.
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-sugar")]
def c_same_type(b : CTypes; a, t : int) : bool => a == t || (a >= 0 && t >= 0 && b.unqualified[a] == b.unqualified[t] && b.quals[a] == b.quals[t])

//! The canonical type of pool type `t`, clang's `getCanonicalType`: its canonical unqualified type
//! with its qualifiers; `t` itself when no typedef or `typeof` entry is in it. -1 for -1.
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-sugar")]
def c_canonical(var b : CTypes; t : int) : int {
    return t if (t < 0)
    return c_qualified(b, b.unqualified[t], b.quals[t])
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
//! The count of an array of variable length, built only while a loop-hint count is typed, whose
//! `sizeof` clang's integer-constant-expression check rejects.
let C_VARIABLE_COUNT = -3

let C_CONST = 1
let C_VOLATILE = 2
let C_RESTRICT = 4

//! Pool type `t` with qualifiers `q` added: an array's element takes them (C11 6.7.3p9), a function
//! type none.
//! A qualified type's own entry is keyed by its base as written, a typedef entry kept, which
//! `written` holds.
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-sugar")]
def c_qualified(var b : CTypes; t, q : int) : int {
    return t if (t < 0 || q == 0 || b.pool[t].k == "func")
    if (b.pool[t].k == "array") {
        let count = b.pool[t].count
        let elem = c_qualified(b, b.pool[t].elem, q)
        return array_of(b, elem, count)
    }
    let all = b.quals[t] | q
    return t if (all == b.quals[t] && b.sugar_of[t] != -1)
    let base = b.sugar_of[t] == -1 && b.written[t] >= 0 ? b.written[t] : t
    let key = "q{all}:{base}"
    let known = b.pool_index?[key] ?? -1
    return known if (known >= 0)
    let idx = length(b.pool)
    var copy := b.pool[base]
    b.pool |> emplace(copy)
    b.pool_index[key] = idx
    push_entry(b, all, b.unqualified[base], -1, base)
    return idx
}

//! Pool type `t`, a typedef entry, with qualifiers `q` written over its name: `c_qualified`'s type,
//! but its own entry where that type keeps no such spelling, `spelled_over` and `spelled_quals`
//! holding the name and the written qualifiers: a qualifier over a typedef of an array type, which
//! goes into the element, and one the typedef's type already carries (`const CI`, `CI` itself).
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-sugar")]
def c_spelled_qualified(var b : CTypes; t, q : int) : int {
    let qualified = c_qualified(b, t, q)
    let lost = b.pool[t].k == "array" || (b.quals[t] & q) != 0
    return qualified if (q == 0 || b.sugar_of[t] < 0 || !lost)
    let key = "qs{q}:{t}"
    let known = b.pool_index?[key] ?? -1
    return known if (known >= 0)
    let idx = length(b.pool)
    var copy := b.pool[qualified]
    b.pool |> emplace(copy)
    b.pool_index[key] = idx
    push_entry(b, b.quals[qualified], b.unqualified[qualified], -1, qualified == t ? t : b.written[qualified])
    b.spelled_over[idx] = t
    b.spelled_quals[idx] = q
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
    let canonical = c_canonical(b, pt)
    if (canonical != pt) {
        // a typedef or `typeof` entry, or a type over one, is written as its canonical type, but
        // where its spelling names msvc's `va_list` or glibc's record in an array of one
        let idx = c_va_named(b, pt) ? c_types_use(b, b.va_record) : c_va_held(b, pt) ? va_parts_use(b, pt) : jmp_named(b, pt, true) ? spelled_use(b, pt, true) : c_types_use(b, canonical)
        b.used[pt] = idx
        return idx
    }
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
    return parts_use(b, pt, false)
}

// the table index of composite pool type `pt` built from its parts' table indices: each part's use,
// or with `spelled` its use as its spelling reads (`spelled_use`)
def private parts_use(var b : CTypes; pt : int; spelled : bool) : int {
    var t := b.pool[pt]
    if (t.k == "ptr") {
        t.to = spelled ? spelled_use(b, t.to, false) : c_types_use(b, t.to)
    } elif (t.k == "array") {
        t.elem = spelled ? spelled_use(b, t.elem, false) : c_types_use(b, t.elem)
    } elif (t.k == "func") {
        t.ret = spelled ? spelled_use(b, t.ret, false) : c_types_use(b, t.ret)
        for (i in range(length(t.params))) {
            t.params[i] = spelled ? spelled_use(b, t.params[i], false) : c_types_use(b, t.params[i])
        }
    }
    let key = c_type_key(t)
    t.name = ""
    return intern(b, key, t)
}

// pool type `x` as Dumper A reads its type spelling (clang's desugared type): its qualifiers
// stripped, at the `top` its typedef names too; -1 where a typedef name in a part or a `typeof`
// stands, which Dumper A reads by its canonical type
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-spelled")]
def private spelled_base(b : CTypes; x : int; top : bool) : int {
    var w = x
    while (b.written[w] >= 0) {
        let sugar = b.sugar_of[w]
        return -1 if (sugar == C_SUGAR_TYPEOF || (sugar != -1 && !top))
        w = b.written[w]
    }
    return w
}

// whether pool type `x`'s spelling holds an array of one glibc's record whose element is spelled
// by a typedef name (`T[1]`), which Dumper A reads as an array of the record, not as the record
// `struct __jmp_buf_tag[1]` is
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-spelled")]
def private jmp_named(b : CTypes; x : int; top : bool) : bool {
    let w = b.jmp_record >= 0 ? spelled_base(b, x, top) : -1
    return false if (w < 0 || b.unqualified[w] == w)
    assume t = b.pool[w]
    if (t.k == "array" && t.count == 1 && b.unqualified[t.elem] == b.jmp_record) {
        return spelled_base(b, t.elem, false) != b.jmp_record
    } elif (t.k == "ptr") {
        return jmp_named(b, t.to, false)
    } elif (t.k == "array") {
        return jmp_named(b, t.elem, false)
    } elif (t.k == "func") {
        for (q in t.params) {
            return true if (jmp_named(b, q, false))
        }
        return jmp_named(b, t.ret, false)
    }
    return false
}

// the table index of pool type `x` as its spelling reads (`spelled_base`, `jmp_named`): an array of
// one record named by a typedef the array of the record, a composite holding one built from its
// parts so read; any other type its canonical type's
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-spelled")]
def private spelled_use(var b : CTypes; x : int; top : bool) : int {
    let w = spelled_base(b, x, top)
    return c_types_use(b, x) if (w < 0 || !jmp_named(b, w, false))
    let named_array = b.pool[w].k == "array" && b.pool[w].count == 1 && b.unqualified[b.pool[w].elem] == b.jmp_record
    return parts_use(b, w, !named_array)
}

//! Whether pool type `x` is msvc's `va_list` as Dumper A spells it: qualifiers and typedef names
//! at its top lead to the `__builtin_va_list` entry, no `typeof` among them.
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-va-list")]
def c_va_named(b : CTypes; x : int) : bool {
    return false if (b.va_sugar < 0)
    var w = x
    while (w >= 0 && w != b.va_sugar && b.sugar_of[w] != C_SUGAR_TYPEOF) {
        w = b.written[w]
    }
    return w >= 0 && w == b.va_sugar
}

//! Whether pool type `x` is a pointer, an array or a function one part of which is msvc's
//! `va_list` or holds it.
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-va-list")]
def c_va_held(b : CTypes; x : int) : bool {
    return false if (b.va_sugar < 0)
    assume t = b.pool[x]
    if (t.k == "ptr") {
        return c_va_named(b, t.to) || c_va_held(b, t.to)
    } elif (t.k == "array") {
        return c_va_named(b, t.elem) || c_va_held(b, t.elem)
    } elif (t.k == "func") {
        for (q in t.params) {
            return true if (c_va_named(b, q) || c_va_held(b, q))
        }
        return c_va_named(b, t.ret) || c_va_held(b, t.ret)
    }
    return false
}

// the table index of pool type `x` that `c_va_held`: a pointer to msvc's `va_list` or an array of
// them is Dumper A's own refusal; any other is built from its parts' uses, a `va_list` one the record
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-va-list")]
def private va_parts_use(var b : CTypes; x : int) : int {
    assume t = b.pool[x]
    if ((t.k == "ptr" && c_va_named(b, t.to)) || (t.k == "array" && c_va_named(b, t.elem))) {
        opaque_refused(b, "a pointer to a `va_list` or an array of them")
        return c_types_use(b, c_canonical(b, x))
    }
    return parts_use(b, x, false)
}

// the pool type Dumper A reads pool type `pt`'s spelling as, where the spelling carries an opaque
// record; -1 for any other type, the record itself included, and -1 with the error set for a shape
// whose spelling the builder does not read as Dumper A does
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-spellings")]
def private opaque_spelling(var b : CTypes; pt : int) : int {
    let u = b.unqualified[pt]
    if (is_jmp_buf(b, u)) {
        // glibc's `jmp_buf`, `struct __jmp_buf_tag[1]`, is the record as Dumper A spells it
        return b.jmp_record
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
            // Dumper A's own refusal of the same shapes ("a pointer to a `va_list` or an array of them")
            opaque_refused(b, "a pointer to a `va_list` or an array of them")
        }
    }
    return -1
}

// whether unqualified pool type `u` is glibc's `jmp_buf`, an array of one `struct __jmp_buf_tag`
def private is_jmp_buf(b : CTypes; u : int) : bool => b.jmp_record >= 0 && b.pool[u].k == "array" && b.pool[u].count == 1 && b.unqualified[b.pool[u].elem] == b.jmp_record

//! Whether pool type `t` is glibc's `jmp_buf` record or, through arrays, holds it: a type whose
//! size and alignment Dumper A takes from its 4-byte opaque record, not clang's.
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-jmp-buf")]
def c_holds_jmp(b : CTypes; t : int) : bool {
    return false if (b.jmp_record < 0 || t < 0)
    var u = b.unqualified[t]
    while (b.pool[u].k == "array") {
        u = b.unqualified[b.pool[u].elem]
    }
    return u == b.jmp_record
}

// the error at the declaration being read, a shape of an opaque record the builder does not read
def private opaque_refused(var b : CTypes; what : string) {
    if (empty(b.err)) {
        b.err = "{b.anchor_at.file}:{b.anchor_at.line}:{b.anchor_at.col}: {what} is not typed yet"
    }
}

//! Pool record `pt` made the opaque record `name` Dumper A writes (`converter/ARCHITECTURE.md`
//! section 2): one field `field` of pool type `field_t`, of size `size` and alignment `align`.
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-opaque")]
def c_make_opaque(var b : CTypes; pt : int; name : string; size, align : int; field : string; field_t : int) {
    b.opaque[pt] = COpaque(name = name, field = field, field_t = field_t, size = size, align = align)
}

//! The pool type clang's `__builtin_va_list` names (`va_builtin`).
def c_va_builtin(var b : CTypes) : int => va_builtin(b)

// the pool type clang's `__builtin_va_list` names: under linux the array of one opaque `va_list`
// record of `unsigned long long words[3]` (24 bytes), clang's `struct __va_list_tag[1]`; under
// msvc an entry over clang's `char *` (`C_SUGAR_VA_LIST`), which the table writes as the opaque
// record of `words[1]` (8 bytes)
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
    if (msvc && b.va_sugar < 0) {
        b.va_sugar = c_sugared(b, C_SUGAR_VA_LIST, pointer(b, c_builtin(b, "char")))
    }
    return msvc ? b.va_sugar : array_of(b, b.va_record, 1)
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
    slot.builtin_va_list = pt == b.va_record
    slot.builtin_jmp_buf = pt == b.jmp_record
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

//! Whether pool type `t` is linux's x87 `long double` or an array of them: clang's `long double` is
//! 16 bytes aligned to 16 where the C-IR's 64-bit type and `sizeof` have 8.
def c_is_x87(b : CTypes; t : int) : bool {
    var u = b.unqualified[t]
    while (b.pool[u].k == "array") {
        u = b.unqualified[b.pool[u].elem]
    }
    return !is_msvc(b.tu.target) && b.pool[u].k == "float" && b.pool[u].spell == "long double"
}

//! The bytes clang gives a value of pool type `t`: `c_type_size`, an x87 `long double`'s 16.
def c_clang_size(b : CTypes; t : int) : int64 {
    let size = c_type_size(b, t)
    return c_is_x87(b, t) && size > 0l ? size * 2l : size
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

// the C library functions clang declares itself, with the prototypes the pinned clang gives them:
// its library builtins of C and GNU C (`LIBBUILTIN`, a header named) whose types the dialect spells
// without a header's type (`FILE`, `jmp_buf`, `va_list`, `wchar_t`, `_Complex` aside), in
// `c_builtin_spelled`'s spellings, and whether each is variadic
let private LIBRARY_BUILTINS <- {
    "_Block_object_assign" => ("void", ["void*", "const void*", "const int"], false),
    "_Block_object_dispose" => ("void", ["const void*", "const int"], false),
    "_Exit" => ("void", ["int"], false),
    "__cospi" => ("double", ["double"], false),
    "__cospif" => ("float", ["float"], false),
    "__exp10" => ("double", ["double"], false),
    "__exp10f" => ("float", ["float"], false),
    "__finite" => ("int", ["double"], false),
    "__finitef" => ("int", ["float"], false),
    "__finitel" => ("int", ["long double"], false),
    "__sinpi" => ("double", ["double"], false),
    "__sinpif" => ("float", ["float"], false),
    "__tanpi" => ("double", ["double"], false),
    "__tanpif" => ("float", ["float"], false),
    "_exit" => ("void", ["int"], false),
    "abort" => ("void", array<string>(), false),
    "abs" => ("int", ["int"], false),
    "acos" => ("double", ["double"], false),
    "acosf" => ("float", ["float"], false),
    "acosh" => ("double", ["double"], false),
    "acoshf" => ("float", ["float"], false),
    "acoshl" => ("long double", ["long double"], false),
    "acosl" => ("long double", ["long double"], false),
    "aligned_alloc" => ("void*", ["size_t", "size_t"], false),
    "alloca" => ("void*", ["size_t"], false),
    "asin" => ("double", ["double"], false),
    "asinf" => ("float", ["float"], false),
    "asinh" => ("double", ["double"], false),
    "asinhf" => ("float", ["float"], false),
    "asinhl" => ("long double", ["long double"], false),
    "asinl" => ("long double", ["long double"], false),
    "atan" => ("double", ["double"], false),
    "atan2" => ("double", ["double", "double"], false),
    "atan2f" => ("float", ["float", "float"], false),
    "atan2l" => ("long double", ["long double", "long double"], false),
    "atanf" => ("float", ["float"], false),
    "atanh" => ("double", ["double"], false),
    "atanhf" => ("float", ["float"], false),
    "atanhl" => ("long double", ["long double"], false),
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
    "finite" => ("int", ["double"], false),
    "finitef" => ("int", ["float"], false),
    "finitel" => ("int", ["long double"], false),
    "floor" => ("double", ["double"], false),
    "floorf" => ("float", ["float"], false),
    "floorl" => ("long double", ["long double"], false),
    "fma" => ("double", ["double", "double", "double"], false),
    "fmaf" => ("float", ["float", "float", "float"], false),
    "fmal" => ("long double", ["long double", "long double", "long double"], false),
    "fmax" => ("double", ["double", "double"], false),
    "fmaxf" => ("float", ["float", "float"], false),
    "fmaximum_num" => ("double", ["double", "double"], false),
    "fmaximum_numf" => ("float", ["float", "float"], false),
    "fmaximum_numl" => ("long double", ["long double", "long double"], false),
    "fmaxl" => ("long double", ["long double", "long double"], false),
    "fmin" => ("double", ["double", "double"], false),
    "fminf" => ("float", ["float", "float"], false),
    "fminimum_num" => ("double", ["double", "double"], false),
    "fminimum_numf" => ("float", ["float", "float"], false),
    "fminimum_numl" => ("long double", ["long double", "long double"], false),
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
    "memalign" => ("void*", ["size_t", "size_t"], false),
    "memccpy" => ("void*", ["void*", "const void*", "int", "size_t"], false),
    "memchr" => ("void*", ["const void*", "int", "size_t"], false),
    "memcmp" => ("int", ["const void*", "const void*", "size_t"], false),
    "memcpy" => ("void*", ["void*", "const void*", "size_t"], false),
    "memmove" => ("void*", ["void*", "const void*", "size_t"], false),
    "mempcpy" => ("void*", ["void*", "const void*", "size_t"], false),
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
    "roundeven" => ("double", ["double"], false),
    "roundevenf" => ("float", ["float"], false),
    "roundevenl" => ("long double", ["long double"], false),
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
    "sincos" => ("void", ["double", "double*", "double*"], false),
    "sincosf" => ("void", ["float", "float*", "float*"], false),
    "sincosl" => ("void", ["long double", "long double*", "long double*"], false),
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
    "strlcat" => ("size_t", ["char*", "const char*", "size_t"], false),
    "strlcpy" => ("size_t", ["char*", "const char*", "size_t"], false),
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

// the C library functions of `LIBRARY_BUILTINS` the pinned clang declares `noreturn`
let private LIBRARY_NORETURN = fixed_array("_Exit", "_exit", "abort", "exit")

//! C library function `name`'s type (`LIBRARY_BUILTINS`) quoted as clang's diagnostics print it: its
//! result around its parameters, `void` for none, `...` last when variadic, a pointer's `*` and
//! `restrict` after its pointee, ` __attribute__((noreturn))` after a `noreturn` one's parameters,
//! and `size_t` as clang's `__size_t` with the type spelled out after it in ` (aka '...')`.
[arch(at="ARCHITECTURE_CLANG_ERRORS.md#c-exprs-implicit-call")]
def c_library_type_text(b : CTypes; name : string) : string {
    var text = ""
    get(LIBRARY_BUILTINS, name) $(proto) {
        let sized = proto._0 == "size_t" || has_value(proto._1, "size_t")
        let attr = has_value(LIBRARY_NORETURN, name) ? " __attribute__((noreturn))" : ""
        let sugared = library_signature(b, proto._0, proto._1, proto._2, true)
        text = sized ? "'{sugared}{attr}' (aka '{library_signature(b, proto._0, proto._1, proto._2, false)}{attr}')" : "'{sugared}{attr}'"
    }
    return text
}

// a `LIBRARY_BUILTINS` prototype as clang prints it, `size_t` as `__size_t` when `sugared`
def private library_signature(b : CTypes; ret : string; params : array<string>; variadic : bool; sugared : bool) : string {
    var listed = join([for (q in params); library_slot(b, q, sugared)], ", ")
    listed = empty(params) ? (variadic ? "..." : "void") : variadic ? "{listed}, ..." : listed
    let result = library_slot(b, ret, sugared)
    return ends_with(result, "*") ? "{result}({listed})" : "{result} ({listed})"
}

// one `c_builtin_spelled` spelling `s` as clang prints it: `T *`, `T *restrict`, `size_t` as
// `__size_t` when `sugared`, else as the dialect's unsigned type of its width
def private library_slot(b : CTypes; s : string; sugared : bool) : string {
    let restricted = ends_with(s, " restrict")
    let rest = restricted ? slice(s, 0, length(s) - length(" restrict")) : s
    let star = find(rest, "*")
    let base = star < 0 ? rest : slice(rest, 0, star)
    let stars = star < 0 ? "" : slice(rest, star)
    let wide = b.tu.target.long_w == 64 ? "unsigned long" : "unsigned long long"
    let spelled = base == "size_t" || base == "uint64" ? (sugared && base == "size_t" ? "__size_t" : wide) : base
    return empty(stars) ? spelled : "{spelled} {stars}{restricted ? "restrict" : ""}"
}

//! The pool function type clang's implicit declaration gives C library function `sym` when a
//! declaration of it, not `static`, is the first the unit makes (no own header declares it
//! either); -1 otherwise.
def c_library_function(var b : CTypes; var p : CParser; sym : int) : int {
    return -1 if (key_exists(b.prior, sym) || key_exists(b.library_functions, sym))
    var t = -1
    get(LIBRARY_BUILTINS, c_symbol_text(p.unit, sym)) $(proto) {
        var params <- [for (q in proto._1); c_builtin_spelled(b, q)]
        t = function_of(b, c_builtin_spelled(b, proto._0), params, proto._2)
    }
    return t
}

//! Whether a declaration of pool type `own`, `proto` when it has a prototype, leaves C library
//! function type `lib` (`c_library_function`) the library's as clang merges it: the library's type
//! itself, or no prototype compatible with it (the same result, no `...`, every parameter its own
//! promoted type), whose composite is the library's prototype (`extern void exit();` is `void (int)`).
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-library")]
def c_library_kept(var b : CTypes; own, lib : int; proto : bool) : bool {
    return true if (b.unqualified[own] == lib)
    return false if (proto)
    assume lt = b.pool[lib]
    var compatible = !lt.variadic && b.unqualified[b.pool[b.unqualified[own]].ret] == b.unqualified[lt.ret]
    for (q in lt.params) {
        let u = b.unqualified[q]
        compatible = compatible && c_promoted(b, u) == u
    }
    return compatible
}

//! A file-scope declaration of C library function `sym` of pool type `own`, `proto` when it has a
//! prototype, against the library's type `lib` (`c_library_function`), as clang merges it and
//! Dumper A lowers it: one `c_library_kept` keeps takes the library's type as its composite; any
//! other has the library's type interned first, as Dumper A reads it before the declaration, and
//! keeps its own, and another integer result than the library's (`_Bool` aside) records the
//! library's for its calls (`library_results`). False with the error set where Dumper A fails: a
//! prototype with other parameters (a data pointer for a data pointer aside) or `...`, or another
//! result than one integer for another.
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-library")]
def c_library_redeclared(var b : CTypes; var p : CParser; sym, own, lib : int; proto : bool; tok : int) : bool {
    if (c_library_kept(b, own, lib, proto)) {
        if (b.unqualified[own] != lib) {
            b.prior[sym] = lib
            b.prototyped[sym] = true
        }
        return true
    }
    assume lt = b.pool[lib]
    assume ot = b.pool[b.unqualified[own]]
    let name = c_symbol_text(p.unit, sym)
    var same_params = ot.variadic == lt.variadic && length(ot.params) == length(lt.params)
    for (q, l in ot.params, lt.params) {
        same_params = same_params && (b.unqualified[q] == b.unqualified[l] || (data_pointer(b, q) && data_pointer(b, l)))
    }
    if (proto && !same_params) {
        refuse(b, p, tok, "'{name}' declared with other parameters than the C library's", " (C99 6.2.7; Dumper A does not lower it)")
        return false
    }
    let ret_o = b.unqualified[ot.ret]
    let ret_l = b.unqualified[lt.ret]
    let integers = b.pool[ret_o].k == "int" && b.pool[ret_l].k == "int" && b.pool[ret_o].spell != "_Bool"
    if (ret_o != ret_l && !integers) {
        refuse(b, p, tok, "'{name}' declared with another result than the C library's, other than one integer for another,", " (C99 6.2.7; Dumper A does not lower it)")
        return false
    }
    c_types_use(b, lib)
    if (ret_o != ret_l) {
        b.library_results[sym] = ret_l
        if (!proto) {
            b.library_unprototyped |> insert(sym)
        }
    }
    return true
}

// whether pool type `t` is a pointer to an object type
def private data_pointer(b : CTypes; t : int) : bool {
    let u = b.unqualified[t]
    return b.pool[u].k == "ptr" && b.pool[b.unqualified[b.pool[u].to]].k != "func"
}

def private function_of(var b : CTypes; ret : int; var params : array<int>; variadic : bool) : int {
    var t = CirType(k = "func", ret = ret, variadic = variadic)
    t.params <- [for (x in params); b.quals[x] == 0 ? x : b.unqualified[x]]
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

//! False with the error set at the attribute when list `at` holds one naming one of `TYPE_ATTRIBUTES`:
//! on a list of a variable, a typedef or a parameter (`subject`), clang's for a `mode` whose argument
//! clang rejects (`mode_error`), else the refusal; a `mode` the caller applies (`moded`, `c_moded`) or
//! one in a type name, which clang ignores, passes.
def c_plain_attributes(var b : CTypes; var p : CParser; at : int; subject : bool = false; moded : bool = false) : bool {
    var n = at
    while (n >= 0) {
        if (p.ast.nodes[n].kind == CNode.ATTRIBUTE) {
            for (t in range(p.ast.nodes[n].a, p.ast.nodes[n].b + 1)) {
                let mode = subject ? mode_error(p, t) : ""
                if (!empty(mode)) {
                    c_clang_error(b, c_where(p.unit, t), mode)
                    return false
                }
                let passes = (moded || b.in_type_name > 0) && attribute_word(c_spelling(p.unit, t)) == "mode"
                if (has_value(TYPE_ATTRIBUTES, c_spelling(p.unit, t)) && !passes) {
                    refuse(b, p, t, "the attribute '{c_spelling(p.unit, t)}', which changes a type,")
                    return false
                }
            }
        }
        n = p.ast.nodes[n].next
    }
    return true
}

//! The kind of declaration an attribute is written on, which decides what the attribute does.
enum CAttrSite {
    FUNCTION
    STATIC_OBJECT
    AUTOMATIC
    TYPEDEF
    UNION
    MEMBER
    PARAMETER
    OTHER
}

//! What the builder does with an attribute at a site.
enum CAttrVerdict {
    DROP
    READ
    REFUSE
}

// the attributes the converted program would not act on, each with the sites clang attaches it at
let private REFUSED_ATTRIBUTES <- {
    "constructor" => [CAttrSite.FUNCTION],
    "destructor" => [CAttrSite.FUNCTION],
    "ifunc" => [CAttrSite.FUNCTION],
    "naked" => [CAttrSite.FUNCTION],
    "alias" => [CAttrSite.FUNCTION, CAttrSite.STATIC_OBJECT],
    "weakref" => [CAttrSite.FUNCTION, CAttrSite.STATIC_OBJECT, CAttrSite.PARAMETER],
    "cleanup" => [CAttrSite.AUTOMATIC],
    "transparent_union" => [CAttrSite.UNION]
}

// the attributes the builder's readers act on
let private READ_ATTRIBUTES <- ["packed", "aligned", "ms_struct", "mode", "vector_size", "ext_vector_type"]

//! The verdict on attribute `name`, in either spelling, written at `site`.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def c_attribute_verdict(name : string; site : CAttrSite; defined : bool = true) : CAttrVerdict {
    let word = attribute_word(name)
    var refused = false
    get(REFUSED_ATTRIBUTES, word) $(sites) {
        refused = has_value(sites, site)
    }
    refused ||= word == "weak" && !defined && (site == CAttrSite.FUNCTION || site == CAttrSite.STATIC_OBJECT)
    return refused ? CAttrVerdict.REFUSE : has_value(READ_ATTRIBUTES, word) ? CAttrVerdict.READ : CAttrVerdict.DROP
}

//! Calls `blk` with the name token of each attribute of list `at`.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def c_each_attribute(p : CParser; at : int; blk : block<(name : int) : void>) {
    var n = at
    while (n >= 0) {
        let node = p.ast.nodes[n]
        if (node.kind == CNode.ATTRIBUTE) {
            var depth = 0
            var named = false
            for (t in range(node.a + 1, node.b + 1)) {
                let k = p.unit.toks[t].kind
                if (k == int(CTok.LPAREN) || k == int(CTok.RPAREN)) {
                    depth += k == int(CTok.LPAREN) ? 1 : -1
                    named = k == int(CTok.LPAREN) && depth == 2
                } elif (depth == 2 && k == int(CTok.COMMA)) {
                    named = true
                } elif (named) {
                    invoke(blk, t)
                    named = false
                }
            }
        }
        n = node.next
    }
}

//! Calls `blk` with the name token of each attribute of a declaration: of specifiers `specs`, of
//! init-declarator `id` (-1 for none) after its declarator, on the declarator's pointers and
//! around its parentheses.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def c_each_declaration_attribute(p : CParser; specs, id : int; blk : block<(name : int) : void>) {
    c_each_attribute_of(p, specs, id < 0 ? -1 : p.ast.nodes[id].d, id < 0 ? -1 : p.ast.nodes[id].a, blk)
}

//! Calls `blk` with the name token of each attribute of specifiers `specs`, of list `after` past a
//! declarator, on the pointers of declarator `d` and around its parentheses.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def c_each_attribute_of(p : CParser; specs, after, d : int; blk : block<(name : int) : void>) {
    c_each_attribute(p, specs, blk)
    c_each_attribute(p, after, blk)
    var n = d
    while (n >= 0) {
        let node = p.ast.nodes[n]
        if (node.kind == CNode.D_POINTER || node.kind == CNode.D_PAREN) {
            c_each_attribute(p, node.b, blk)
        } elif (node.kind != CNode.D_ARRAY && node.kind != CNode.D_FUNCTION) {
            break
        }
        n = node.a
    }
}

// the name token of the first type-changing attribute (`TYPE_ATTRIBUTES`) of list `at`, a `mode`
// only with `modes`; -1 for none
def private type_word(p : CParser; at : int; modes : bool = true) : int {
    var found = -1
    c_each_attribute(p, at) $(t) {
        if (found < 0 && has_value(TYPE_ATTRIBUTES, c_spelling(p.unit, t)) && (modes || attribute_word(c_spelling(p.unit, t)) != "mode")) {
            found = t
        }
    }
    return found
}

//! The name token of the first type-changing attribute (`TYPE_ATTRIBUTES`) Dumper A refuses at the
//! declared name, of a declaration of specifiers `specs`, attribute list `after` past its declarator
//! and declarator `d`: of the specifiers, of `after` unless the declared type is a pointer or a
//! function, around the declarator's parentheses, and in its parameters' declarations; -1 for none.
//! One on a pointer, or after a pointer or function declarator, makes a vector of a pointer or a
//! function, clang's error at the attribute, where the declarator's reader refuses it.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def c_type_attribute(p : CParser; specs, after, d : int) : int => c_type_attribute_at(p, specs, after, d).x

//! `c_type_attribute`'s token (x) with the declaration it stands on (y): -1 for the declaration's
//! own specifiers or `after`, a parameter node for one in a parameter's declaration, -2 for one
//! around the declarator's parentheses.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def c_type_attribute_at(p : CParser; specs, after, d : int; modes : bool = true) : int2 {
    var found = int2(-1, -1)
    var top = CNode.D_NAME
    var n = d
    while (n >= 0 && found.x < 0) {
        let node = p.ast.nodes[n]
        break if (node.kind != CNode.D_POINTER && node.kind != CNode.D_PAREN && node.kind != CNode.D_ARRAY && node.kind != CNode.D_FUNCTION)
        if (node.kind == CNode.D_PAREN) {
            found = int2(type_word(p, node.b, modes), -2)
        } else {
            top = node.kind
        }
        var param = node.kind == CNode.D_FUNCTION && node.op != 2 ? node.b : -1
        while (param >= 0 && found.x < 0) {
            found = c_type_attribute_at(p, p.ast.nodes[param].a, p.ast.nodes[param].c, p.ast.nodes[param].b, modes)
            found.y = found.y == -1 ? param : found.y
            param = p.ast.nodes[param].next
        }
        n = node.a
    }
    let in_specs = type_word(p, specs, modes)
    let past = top == CNode.D_POINTER || top == CNode.D_FUNCTION || top == CNode.D_ARRAY ? -1 : type_word(p, after, modes)
    return in_specs >= 0 ? int2(in_specs, -1) : past >= 0 ? int2(past, -1) : found
}

// the type a `vector_size` on a declaration of specifiers `specs` and declarator `d` makes a vector
// of, when the declarator declares the specifiers' type itself: x the pool type, -1 for one clang
// takes no vector of, spelled as clang prints it; x -2 for one the builder does not judge
def private vector_element(var b : CTypes; var p : CParser; specs, d : int) : tuple<t : int; spelled : string> {
    let unjudged = (t = -2, spelled = "")
    var n = d
    while (n >= 0 && p.ast.nodes[n].kind == CNode.D_PAREN) {
        n = p.ast.nodes[n].a
    }
    return unjudged if (n >= 0 && p.ast.nodes[n].kind != CNode.D_NAME)
    var at = specs
    while (at >= 0) {
        let s = p.ast.nodes[at]
        if (s.kind == CNode.SPEC_RECORD || s.kind == CNode.SPEC_ENUM) {
            return unjudged if (s.a < 0)
            let kind = s.kind == CNode.SPEC_ENUM ? "enum" : s.op == int(CTok.UNION) ? "union" : "struct"
            return (t = -1, spelled = "{kind} {c_symbol_text(p.unit, s.a)}")
        } elif (s.kind == CNode.SPEC_TYPEDEF_NAME) {
            let named = b.typedefs?[s.a] ?? -1
            return unjudged if (named < 0)
            let u = b.unqualified[named]
            let scalar = b.pool[u].k == "float" || b.pool[u].k == "int" && b.pool[u].spell != "_Bool"
            return (t = scalar ? named : -1, spelled = c_symbol_text(p.unit, s.a))
        } elif (s.kind == CNode.SPEC_TYPEOF_EXPR || s.kind == CNode.SPEC_TYPEOF_TYPE || s.kind == CNode.SPEC_ATOMIC_TYPE || s.kind == CNode.SPEC_KEYWORD && (s.op == int(CTok.COMPLEX) || s.op == int(CTok.ATOMIC))) {
            return unjudged
        }
        at = s.next
    }
    var set = 0
    at = specs
    while (at >= 0) {
        let k = p.ast.nodes[at].op
        if (p.ast.nodes[at].kind == CNode.SPEC_KEYWORD && k >= int(CTok.VOID) && k <= int(CTok.BOOL)) {
            set |= k == int(CTok.LONG) && (set & bit(CTok.LONG)) != 0 ? LONG_LONG : 1 << (k - int(CTok.VOID))
        }
        at = p.ast.nodes[at].next
    }
    let t = builtin_type(b, set)
    return unjudged if (t < 0)
    let void_t = b.pool[t].k == "void"
    return (t = b.pool[t].spell == "_Bool" || void_t ? -1 : t, spelled = void_t ? "void" : b.pool[t].spell)
}

// the token clang reports a `vector_size` argument at whose expression `n` starts at token `a`: a
// binary operator's own token, the last of its kind at the argument's top level, else `a`
def private vector_argument_place(p : CParser; n, a : int) : int {
    return a if (p.ast.nodes[n].kind != CNode.BINARY)
    var place = a
    var depth = 0
    var k = a
    while (k < length(p.unit.toks) && (depth > 0 || p.unit.toks[k].kind != int(CTok.RPAREN) && p.unit.toks[k].kind != int(CTok.COMMA))) {
        let kind = p.unit.toks[k].kind
        place = depth == 0 && kind == p.ast.nodes[n].op ? k : place
        depth += kind == int(CTok.LPAREN) ? 1 : kind == int(CTok.RPAREN) ? -1 : 0
        k++
    }
    return place
}

//! clang's error on the type-changing attribute `found` (`c_type_attribute_at`) of a declaration of
//! specifiers `specs` and declarator `d`, with the token it stands at; at -1 for none or one the
//! builder does not judge, and the error already set for a name in the argument no declaration binds.
//! A `vector_size` is judged in clang's order: its argument count, the argument's names, the
//! element type, the argument's value (an integer constant, not negative, under 2^60 bytes, not
//! zero, a multiple of the element's size, no more than 2^32 - 1 elements).
[arch(at="ARCHITECTURE_TYPES.md#c-types-attribute-errors")]
def c_type_attribute_error(var b : CTypes; var p : CParser; found : int2; specs, d : int; declares_function : bool = false) : tuple<at : int; what : string> {
    let none = (at = -1, what = "")
    let on_function = declares_function && found.y < 0
    let mode = on_function ? "" : mode_error(p, found.x)
    return (at = found.x, what = mode) if (!empty(mode))
    if (on_function && attribute_word(c_spelling(p.unit, found.x)) == "mode") {
        return (at = found.x, what = "'mode' attribute only applies to variables, enums, typedefs, and non-static data members")
    }
    return none if (found.y == -2)
    let own = found.y < 0
    return vector_size_error(b, p, found.x, own ? specs : p.ast.nodes[found.y].a, own ? d : p.ast.nodes[found.y].b)
}

// whether decimal digits `s` spell a power of two, of any length
def private decimal_power_of_two(s : string) : bool {
    var digits <- [for (c in s); c - '0']
    while (length(digits) > 1 && digits[0] == 0) {
        digits |> erase(0)
    }
    while (length(digits) > 1 || digits[0] > 1) {
        return false if ((digits[length(digits) - 1] & 1) != 0)
        var carry = 0
        for (digit in digits) {
            let v = carry * 10 + digit
            digit = v / 2
            carry = v % 2
        }
        if (digits[0] == 0) {
            digits |> erase(0)
        }
    }
    return digits[0] == 1
}

// the width clang's `mode` gives machine mode `s` (no vector prefix), 0 for one it does not know
def private mode_width(s : string) : int {
    var w = s == "word" || s == "pointer" || s == "unwind_word" ? 64 : s == "byte" ? 8 : 0
    if (length(s) == 2) {
        peek_data(s) $(c) {
            let c0 = int(c[0])
            let c1 = int(c[1])
            w = c0 == 'Q' ? 8 : c0 == 'H' ? 16 : c0 == 'S' ? 32 : c0 == 'D' ? 64 : c0 == 'X' ? 96 : c0 == 'T' ? 128 : 0
            w = (c0 == 'K' || c0 == 'I') && c1 != 'I' ? 128 : w
            w = c1 == 'F' || c1 == 'C' || c1 == 'I' ? w : 0
        }
    }
    return w
}

// whether clang's `mode` knows machine mode `name`: `__x__` read as `x`, a `V<n>` prefix with `n` a
// power of two before a known mode
def private known_mode(name : string) : bool {
    let s = length(name) >= 4 && starts_with(name, "__") && ends_with(name, "__") ? slice(name, 2, length(name) - 2) : name
    var n = 1
    peek_data(s) $(c) {
        while (length(s) >= 4 && c[0] == uint8('V') && n + 1 < length(s) && is_number(int(c[n]))) {
            n++
        }
    }
    return mode_width(slice(s, n)) != 0 if (n > 1 && decimal_power_of_two(slice(s, 1, n)))
    return mode_width(s) != 0
}

// the integer modes Dumper A types and their widths (`word`, `pointer` and `unwind_word` x86-64's 64 bits)
let private INT_MODES <- {"QI" => 8, "byte" => 8, "HI" => 16, "SI" => 32, "DI" => 64, "word" => 64, "pointer" => 64, "unwind_word" => 64}

// the integer spellings clang gives a mode's width below 64 bits, signed and unsigned
let private INT_MODE_SPELLINGS <- {8 => ("signed char", "unsigned char"), 16 => ("short", "unsigned short"), 32 => ("int", "unsigned int")}

// the name token of the last `mode` attribute of list `at`, else `found`
def private mode_word(p : CParser; at, found : int) : int {
    var last = found
    c_each_attribute(p, at) $(t) {
        if (attribute_word(c_spelling(p.unit, t)) == "mode") {
            last = t
        }
    }
    return last
}

// false with clang's error set at a `mode` of a pointer's own attribute list `at`; a type name's,
// which clang ignores, passes
def private no_pointer_mode(var b : CTypes; p : CParser; at : int) : bool {
    let mode = b.in_type_name > 0 ? -1 : mode_word(p, at, -1)
    return true if (mode < 0)
    c_clang_error(b, c_where(p.unit, mode), "mode attribute only supported for integer and floating-point types")
    return false
}

//! Pool type `t` that declarator `d` (-1 for none) declares with the `mode` attribute applied, as
//! clang types the declaration: the last one of specifiers `specs`, the declarator's parentheses
//! and list `after` past the declarator, in that order. An integer, an enum or `_Bool` becomes the
//! integer of the mode's width, unsigned for an unsigned one or plain `char`; a floating type the
//! floating type of `SF`, `DF` or linux's `XF`; qualifiers kept. `t` when there is none; -1 with
//! clang's error set for a declarator other than a name, another type, a mode of the other kind or
//! msvc's `XF` and `TF`, and the refusal for the modes whose type Dumper A refuses (`TI`, `TF`,
//! `HF`, a complex or a vector mode).
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-mode")]
def c_moded(var b : CTypes; var p : CParser; specs, after, d, t : int) : int {
    var k = mode_word(p, specs, -1)
    var at = d
    while (at >= 0 && p.ast.nodes[at].kind == CNode.D_PAREN) {
        k = mode_word(p, p.ast.nodes[at].b, k)
        at = p.ast.nodes[at].a
    }
    k = mode_word(p, after, k)
    return t if (t < 0 || k < 0)
    let u = b.unqualified[t]
    let kind = b.pool[u].k
    if (at >= 0 && p.ast.nodes[at].kind != CNode.D_NAME || kind != "int" && kind != "enum" && kind != "float") {
        c_clang_error(b, c_where(p.unit, k), "mode attribute only supported for integer and floating-point types")
        return -1
    }
    let args <- attribute_arguments(p, k)
    let name = attribute_word(c_spelling(p.unit, args[0]))
    let msvc = b.tu.target.long_w != 64
    if (msvc && (name == "XF" || name == "TF")) {
        c_clang_error(b, c_where(p.unit, k), "unsupported machine mode '{name}'")
        return -1
    }
    let float_mode = length(name) == 2 && ends_with(name, "F")
    let width = INT_MODES?[name] ?? 0
    if ((float_mode || width > 0) && float_mode != (kind == "float")) {
        c_clang_error(b, c_where(p.unit, k), "type of machine mode does not match type of base type")
        return -1
    }
    let floating = name == "SF" || name == "DF" || name == "XF"
    if (!floating && width == 0) {
        refuse(b, p, k, "the attribute 'mode({name})', whose type Dumper A does not spell,")
        return -1
    }
    var spelled = name == "SF" ? "float" : name == "DF" ? "double" : "long double"
    if (!floating) {
        let signed = b.pool[u].is_signed && b.pool[u].spell != "char"
        let wide = msvc ? ("long long", "unsigned long long") : ("long", "unsigned long")
        let pair = width == 64 ? wide : INT_MODE_SPELLINGS?[width] ?? ("", "")
        spelled = signed ? pair._0 : pair._1
    }
    let moded = c_builtin(b, spelled)
    return c_qualified(b, moded, b.quals[t])
}

// whether an identifier stands among an attribute's tokens from `k` to the list's closing parenthesis
def private names_past(p : CParser; k : int) : bool {
    var depth = 0
    var at = k
    while (at < length(p.unit.toks) && (depth > 0 || p.unit.toks[at].kind != int(CTok.RPAREN))) {
        let kind = p.unit.toks[at].kind
        return true if (kind == int(CTok.IDENTIFIER))
        depth += kind == int(CTok.LPAREN) ? 1 : kind == int(CTok.RPAREN) ? -1 : 0
        at++
    }
    return false
}

// clang's error, at its name, on a `mode` named at token `t` whose arguments clang rejects: none, more
// than one with no name past the first, a literal, or a machine mode it does not know; "" for any
// other token
[arch(at="ARCHITECTURE_TYPES.md#c-types-attribute-errors")]
def private mode_error(p : CParser; t : int) : string {
    return "" if (t < 0 || attribute_word(c_spelling(p.unit, t)) != "mode")
    let args <- attribute_arguments(p, t)
    return "'mode' attribute takes one argument" if (empty(args) || length(args) > 1 && !names_past(p, args[1]))
    return "" if (length(args) != 1 || p.unit.toks[args[0] + 1].kind != int(CTok.RPAREN))
    let k = p.unit.toks[args[0]].kind
    if (k == int(CTok.INT_CONSTANT) || k == int(CTok.FLOAT_CONSTANT) || k == int(CTok.CHAR_CONSTANT) || k == int(CTok.STRING_LITERAL)) {
        return "'mode' attribute requires an identifier"
    }
    let name = c_spelling(p.unit, args[0])
    return k != int(CTok.IDENTIFIER) || known_mode(name) ? "" : "unknown machine mode '{name}'"
}

// clang's error on `vector_size` named at `t` of a declaration of specifiers `specs` and declarator
// `d` (`c_type_attribute_error`)
def private vector_size_error(var b : CTypes; var p : CParser; t, specs, d : int) : tuple<at : int; what : string> {
    let none = (at = -1, what = "")
    let word = attribute_word(c_spelling(p.unit, t))
    return none if (word != "vector_size")
    let args <- attribute_arguments(p, t)
    return (at = t, what = "'vector_size' attribute takes one argument") if (length(args) != 1)
    let n = p.attribute_values?[args[0]] ?? -1
    var v = 0l
    var ty = -1
    b.attribute_argument = true
    let folded = n >= 0 && invoke(b.fold_type, b, p, n, v, ty)
    b.attribute_argument = false
    return (at = args[0], what = "") if (!empty(b.err))
    let elem = vector_element(b, p, specs, d)
    return none if (elem.t == -2)
    return (at = t, what = "invalid vector element type '{elem.spelled}'") if (elem.t < 0)
    return (at = t, what = "vector_size attribute requires an integer constant") if (!folded)
    let signed = b.pool[ty].is_signed
    return (at = vector_argument_place(p, n, args[0]), what = "vector must have non-negative size") if (signed && v < 0l)
    let too_large = signed ? v >= 1152921504606846976l : uint64(v) >= 2305843009213693952ul
    return (at = t, what = "vector size too large") if (too_large)
    return (at = t, what = "zero vector size") if (v == 0l)
    let size = c_clang_size(b, elem.t)
    return (at = t, what = "vector size not an integral multiple of component size") if (size <= 0l || uint64(v) % uint64(size) != 0ul)
    return (at = t, what = "vector size too large") if (uint64(v) / uint64(size) > 4294967295ul)
    return none
}

//! What the builder knows of the declaration an attribute is judged on.
struct CAttrDecl {
    site : CAttrSite
    defined : bool = true //!< the unit defines the declared name
    internal : bool //!< the name has internal linkage, or none as a block's `static`
    local : bool //!< declared in a block
    thread_local : bool
    name : string
    t : int = -1 //!< the declared pool type, -1 when not known
    initialized : bool //!< an object declaration with an initializer
    body : bool //!< a function definition
    at : int = -1 //!< the declared name's token, -1 when not known
    external : bool //!< declared `extern`
}

// the first token of each argument of the attribute named at token `t`
def private attribute_arguments(p : CParser; t : int) : array<int> {
    var args : array<int>
    return <- args if (t + 1 >= length(p.unit.toks) || p.unit.toks[t + 1].kind != int(CTok.LPAREN))
    var depth = 0
    var first = true
    for (k in range(t + 2, length(p.unit.toks))) {
        let kind = p.unit.toks[k].kind
        break if (depth == 0 && kind == int(CTok.RPAREN))
        if (depth == 0 && kind == int(CTok.COMMA)) {
            first = true
            continue
        }
        if (first) {
            args |> push(k)
            first = false
        }
        depth += kind == int(CTok.LPAREN) ? 1 : kind == int(CTok.RPAREN) ? -1 : 0
    }
    return <- args
}

// the parameter count of the function init-declarator `id` declares or points to and whether it is
// variadic; x -1 for one with no prototype, an array, or no function
def private declared_parameters(b : CTypes; p : CParser; id : int) : int2 {
    var f = -1
    var at = id < 0 ? -1 : p.ast.nodes[id].a
    while (at >= 0 && p.ast.nodes[at].kind != CNode.D_NAME) {
        let k = p.ast.nodes[at].kind
        f = k == CNode.D_FUNCTION ? at : k == CNode.D_ARRAY ? -1 : f
        at = p.ast.nodes[at].a
    }
    return int2(-1, 0) if (!c_has_prototype(p, f))
    var count = 0
    var param = c_is_void_list(b, p, p.ast.nodes[f].b) ? -1 : p.ast.nodes[f].b
    while (param >= 0) {
        count++
        param = p.ast.nodes[param].next
    }
    return int2(count, p.ast.nodes[f].op == 1 ? 1 : 0)
}

// clang's error on the declaration attribute `word` is written on, at its name
def private site_error(word : string; decl : CAttrDecl) : string {
    let s = decl.site
    let unnamed = s == CAttrSite.AUTOMATIC || s == CAttrSite.TYPEDEF || s == CAttrSite.PARAMETER
    if (word == "fallthrough") {
        return "'fallthrough' attribute cannot be applied to a declaration"
    } elif (word == "weak" && (s == CAttrSite.AUTOMATIC || decl.internal && (s == CAttrSite.FUNCTION || s == CAttrSite.STATIC_OBJECT))) {
        return "weak declaration cannot have internal linkage"
    } elif (word == "weakref" && decl.local && (s == CAttrSite.AUTOMATIC || s == CAttrSite.STATIC_OBJECT)) {
        return "weakref declaration of '{decl.name}' must be in a global context"
    } elif (word == "no_sanitize" && unnamed) {
        return "'no_sanitize' attribute only applies to functions, Objective-C methods, and global variables"
    } elif (word == "section" && (unnamed || s == CAttrSite.MEMBER)) {
        return "'section' attribute only applies to functions, global variables, Objective-C methods, and Objective-C properties"
    } elif (word == "tls_model" && (unnamed || s == CAttrSite.FUNCTION || s == CAttrSite.STATIC_OBJECT && !decl.thread_local)) {
        return "'tls_model' attribute only applies to thread-local variables"
    }
    return ""
}

// clang's error on the argument count of attribute `word` with `n` arguments, at its name
def private count_error(word : string; n : int) : string {
    if (word == "aligned" && n > 1) {
        return "'aligned' attribute takes no more than 1 argument"
    } elif (word == "annotate" && n == 0) {
        return "'annotate' attribute takes at least 1 argument"
    } elif ((word == "section" || word == "tls_model") && n != 1) {
        return "'{word}' attribute takes one argument"
    }
    return ""
}

// clang's error on a parameter index argument of `nonnull` or `format` on a function of
// `params` (x the count, y 1 when variadic), at the attribute's name
def private index_error(p : CParser; word : string; args : array<int>; params : int2) : string {
    return "" if (params.x < 0)
    if (word == "nonnull") {
        for (i, a in count(), args) {
            let v = c_integer_literal(c_spelling(p.unit, a))
            return "'nonnull' attribute parameter {i + 1} is out of bounds" if (v == 0 || v > params.x && params.y == 0)
        }
    } elif (word == "format" && length(args) == 3) {
        let index = c_integer_literal(c_spelling(p.unit, args[1]))
        let first = c_integer_literal(c_spelling(p.unit, args[2]))
        return "'format' attribute parameter 2 is out of bounds" if (index == 0 || index > params.x)
        return "'format' attribute parameter 3 is out of bounds" if (first > 0 && params.y == 1 && first != params.x + 1)
    }
    return ""
}

// clang's error on the value of `aligned` or `tls_model` argument token `a`, with the token it stands at
def private value_error(var b : CTypes; var p : CParser; word : string; t, a : int) : tuple<at : int; what : string> {
    let single = p.unit.toks[a + 1].kind == int(CTok.RPAREN)
    if (word == "aligned") {
        return aligned_value_error(b, p, t, a)
    } elif (word == "tls_model" && single) {
        let model = c_spelling(p.unit, a)
        let known = model == "\"global-dynamic\"" || model == "\"local-dynamic\"" || model == "\"initial-exec\"" || model == "\"local-exec\""
        return (at = a, what = "tls_model must be \"global-dynamic\", \"local-dynamic\", \"initial-exec\" or \"local-exec\"") if (!known)
    }
    return (at = -1, what = "")
}

// clang's error on the value of `aligned` argument token `a` of the attribute named at `t`: the
// argument's expression folded as an integer constant expression, whose bits make a power of two
// no greater than 2^32, compared in the argument's own signedness
def private aligned_value_error(var b : CTypes; var p : CParser; t, a : int) : tuple<at : int; what : string> {
    let n = p.attribute_values?[a] ?? -1
    return (at = -1, what = "") if (n < 0)
    var v = 0l
    var ty = -1
    b.attribute_argument = true
    let folded = invoke(b.fold_type, b, p, n, v, ty)
    b.attribute_argument = false
    return (at = a, what = "'aligned' attribute requires integer constant") if (!folded)
    return (at = t, what = "requested alignment is not a power of 2") if (v == 0l || (v & (v - 1l)) != 0l)
    let too_large = b.pool[ty].is_signed ? v > 4294967296l : uint64(v) > 4294967296ul
    return (at = t, what = "requested alignment must be 4294967296 bytes or smaller") if (too_large)
    return (at = -1, what = "")
}

// the plain name of attribute spelling `name`, `__x__` as `x`
def private attribute_word(name : string) : string => length(name) > 4 && starts_with(name, "__") && ends_with(name, "__") ? slice(name, 2, length(name) - 2) : name

// the first argument of `cleanup` named at token `t` that is a name no declaration binds, which
// clang's parser reports at every declaration kind; -1 for none
def private cleanup_unbound(b : CTypes; p : CParser; t : int) : int {
    return -1 if (attribute_word(c_spelling(p.unit, t)) != "cleanup")
    let args <- attribute_arguments(p, t)
    for (a in args) {
        let k = p.unit.toks[a + 1].kind
        let single = k == int(CTok.RPAREN) || k == int(CTok.COMMA)
        return a if (single && p.unit.toks[a].kind == int(CTok.IDENTIFIER) && !key_exists(b.ids, p.unit.toks[a].sym))
    }
    return -1
}

// pool type `t` as clang prints it, for a type of builtins, named records and pointers with no
// qualifier; "" for any other
def private clang_spelling(b : CTypes; t : int) : string {
    return "" if (b.quals[t] != 0)
    let k = b.pool[t].k
    if (k == "ptr") {
        let inner = clang_spelling(b, b.pool[t].to)
        return empty(inner) ? "" : ends_with(inner, "*") ? "{inner}*" : "{inner} *"
    } elif (k == "int" || k == "float") {
        return b.pool[t].spell
    } elif (k == "void") {
        return "void"
    } elif ((k == "struct" || k == "union") && !empty(b.pool[t].name)) {
        return "{k} {b.pool[t].name}"
    }
    return ""
}

// clang's canonical spelling of pool type `t` in a diagnostic: `clang_spelling`'s, a function type as
// `R (P, ...)` - `(void)` for an empty prototype (`prototyped`), `()` for none - an array as `E[N]`
def private clang_type_text(b : CTypes; t : int; prototyped : bool) : string {
    let u = b.unqualified[t]
    let k = b.pool[u].k
    if (k == "func") {
        let ret = clang_type_text(b, b.pool[u].ret, true)
        var parts <- [for (x in b.pool[u].params); clang_type_text(b, x, true)]
        if (b.pool[u].variadic) {
            parts |> push("...")
        }
        let list = empty(parts) ? (prototyped ? "void" : "") : join(parts, ", ")
        return "{ret} ({list})"
    } elif (k == "array") {
        let count = b.pool[u].count >= 0 ? string(b.pool[u].count) : ""
        return "{clang_type_text(b, b.pool[u].elem, true)}[{count}]"
    }
    return clang_spelling(b, u)
}

// clang's error on `cleanup` named at `t` with arguments `args` on a block's automatic object of
// pool type `object`: the argument no function, a function of other than one parameter, or one whose
// parameter a pointer to the object does not assign to without a diagnostic (the same type its
// qualifiers aside, or `void`); at -1 for none or a type `clang_spelling` does not spell
def private cleanup_error(b : CTypes; var p : CParser; t : int; args : array<int>; object : int) : tuple<at : int; what : string> {
    let none = (at = -1, what = "")
    return (at = t, what = "'cleanup' attribute takes one argument") if (length(args) != 1)
    let a = args[0]
    let named = p.unit.toks[a].kind == int(CTok.IDENTIFIER) && p.unit.toks[a + 1].kind == int(CTok.RPAREN)
    return (at = a, what = "'cleanup' argument is not a function") if (!named)
    let sym = p.unit.toks[a].sym
    let name = c_symbol_text(p.unit, sym)
    let id = b.ids?[sym] ?? CId(t = -1, old_style = -1)
    return (at = a, what = "'cleanup' argument '{name}' is not a function") if (!id.is_function || id.t < 0)
    let f = b.unqualified[id.t]
    return (at = a, what = "'cleanup' function '{name}' must take 1 parameter") if (length(b.pool[f].params) != 1)
    return none if (object < 0)
    let param = b.unqualified[b.pool[f].params[0]]
    let k = b.pool[param].k
    let to = k == "ptr" ? b.unqualified[b.pool[param].to] : -1
    return none if (to >= 0 && (to == b.unqualified[object] || b.pool[to].k == "void"))
    let param_text = clang_spelling(b, param)
    let object_text = clang_spelling(b, b.unqualified[object])
    return none if (empty(param_text) || empty(object_text))
    let pointer_text = ends_with(object_text, "*") ? "{object_text}*" : "{object_text} *"
    return (at = a, what = "'cleanup' function '{name}' parameter has type '{param_text}' which is incompatible with type '{pointer_text}'")
}

//! clang's parser's error on the attribute named at token `t`: an argument where clang's generated
//! table wants a string literal, at that argument; -1 for none.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attribute-errors")]
def c_attribute_parse_error(p : CParser; t : int) : int {
    let strings = ATTR_STRING_ARGS?[attribute_word(c_spelling(p.unit, t))] ?? 0u
    let args <- attribute_arguments(p, t)
    for (i, a in count(), args) {
        return a if (i < 32 && (strings & (1u << uint(i))) != 0u && p.unit.toks[a].kind != int(CTok.STRING_LITERAL))
    }
    return -1
}

//! clang's error on the attribute named at token `t` of declaration `decl` once parsed, in clang's
//! order: the declaration kind, the argument count, an argument's value; `what` "" for none, else
//! the token it stands at.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attribute-errors")]
def c_attribute_error(var b : CTypes; var p : CParser; t, id : int; decl : CAttrDecl) : tuple<at : int; what : string> {
    let word = attribute_word(c_spelling(p.unit, t))
    let args <- attribute_arguments(p, t)
    let site = site_error(word, decl)
    return (at = t, what = site) if (!empty(site))
    let wrong_count = count_error(word, length(args))
    return (at = t, what = wrong_count) if (!empty(wrong_count))
    if (word == "cleanup" && decl.site == CAttrSite.AUTOMATIC) {
        let cleanup = cleanup_error(b, p, t, args, decl.t)
        return cleanup if (cleanup.at >= 0)
    }
    if (length(args) == 1) {
        let value = value_error(b, p, word, t, args[0])
        return value if (value.at >= 0)
    }
    let callable = decl.site == CAttrSite.FUNCTION || decl.site == CAttrSite.STATIC_OBJECT
    let index = callable ? index_error(p, word, args, declared_parameters(b, p, id)) : ""
    return (at = t, what = index) if (!empty(index))
    return (at = -1, what = "")
}

// whether `alias` or `weakref` named at token `t` on declaration `decl` converts, refused later
// where the program uses the name: a function's declaration or a static object's, no definition,
// the argument one plain string literal; `weakref`'s name of internal linkage, `alias`'s target a
// chain of `alias` names ending at one the unit defines with no `alias` or `weakref` of its own
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private reference_converts(b : CTypes; p : CParser; t : int; decl : CAttrDecl) : bool {
    let word = attribute_word(c_spelling(p.unit, t))
    let site = decl.site == CAttrSite.STATIC_OBJECT || decl.site == CAttrSite.FUNCTION && !decl.body
    return false if (decl.initialized || !site || (word != "alias" && word != "weakref"))
    let args <- attribute_arguments(p, t)
    return false if (length(args) != 1 || p.unit.toks[args[0]].kind != int(CTok.STRING_LITERAL) || p.unit.toks[args[0] + 1].kind != int(CTok.RPAREN))
    return decl.internal if (word == "weakref")
    let quoted = c_spelling(p.unit, args[0])
    var target = slice(quoted, 1, length(quoted) - 1)
    for (_ in range(length(b.alias_targets))) {
        break if (!key_exists(b.alias_targets, target))
        target = b.alias_targets?[target] ?? ""
    }
    let declares = decl.site == CAttrSite.FUNCTION || decl.internal || decl.external
    return declares && !key_exists(b.alias_targets, target) && key_exists(b.defined_names, target) && !key_exists(b.aliased_names, target)
}

let private DEFINES_TENTATIVE = 1 //!< a static object's declaration with no initializer
let private DEFINES_DEFINITION = 2 //!< an initializer or a function body
let private DEFINES_ALIAS = 3 //!< an `alias` or a `weakref`

//! Whether clang drops attribute `word` from a declaration of file-scope name `name` made now: a
//! definition of the name (a body or an initializer) came before; clang warns that the attribute
//! must precede the definition, or that a section does not match, and the definition's own stand.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def c_attribute_after_definition(b : CTypes; name, word : string) : bool =>
    (b.definitions?[name] ?? 0) == DEFINES_DEFINITION && word != "alias" && word != "weakref" && word != "ifunc"

// clang's redefinition error of file-scope declaration `decl` whose attributes hold an `alias` or
// `weakref` (`aliasing`), or which defines a name one of those defined, at its name; noted as made
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private redefinition_error(var b : CTypes; decl : CAttrDecl; aliasing : bool) : tuple<at : int; what : string> {
    return (at = -1, what = "") if (decl.local || decl.at < 0 || (decl.site != CAttrSite.FUNCTION && decl.site != CAttrSite.STATIC_OBJECT))
    let tentative = decl.site == CAttrSite.STATIC_OBJECT && !decl.external ? DEFINES_TENTATIVE : 0
    let made = aliasing ? DEFINES_ALIAS : decl.initialized || decl.body ? DEFINES_DEFINITION : tentative
    let before = b.definitions?[decl.name] ?? 0
    if (made > before) {
        b.definitions[decl.name] = made
    }
    if ((aliasing && before >= DEFINES_DEFINITION) || (made == DEFINES_DEFINITION && before == DEFINES_ALIAS)) {
        return (at = decl.at, what = "redefinition of '{decl.name}'")
    }
    return (at = decl.at, what = "alias definition of '{decl.name}' after tentative definition") if (aliasing && before == DEFINES_TENTATIVE)
    return (at = -1, what = "")
}

// whether `section` attribute `t` names a section the C runtime of target `msvc` calls through at
// startup or exit (`c_startup_section_name`); a name spelled with an escape is taken as one
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private startup_section(p : CParser; t : int; msvc : bool) : bool {
    let args <- attribute_arguments(p, t)
    return false if (length(args) != 1)
    var plain = true
    let name = build_string() $(var writer) {
        var k = args[0]
        while (k < length(p.unit.toks) && p.unit.toks[k].kind == int(CTok.STRING_LITERAL)) {
            let quoted = c_spelling(p.unit, k)
            plain &&= starts_with(quoted, "\"") && find(quoted, "\\") < 0
            writer |> write(slice(quoted, 1, length(quoted) - 1))
            k++
        }
    }
    return !plain || c_startup_section_name(name, msvc)
}

//! Whether section `name` is one the C runtime of the target calls through at startup or exit: on
//! linux `.init_array`, `.fini_array`, `.preinit_array`, `.ctors`, `.dtors`, `.init`, `.fini`, each
//! alone or with a `.` suffix; on the `msvc` target the `.CRT$X` ones only.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def c_startup_section_name(name : string; msvc : bool) : bool {
    return starts_with(name, ".CRT$X") if (msvc)
    for (run in [".init_array", ".fini_array", ".preinit_array", ".ctors", ".dtors", ".init", ".fini"]) {
        return true if (name == run || starts_with(name, "{run}."))
    }
    return false
}

//! False with the error set when the attributes of specifiers `specs` and of init-declarator `id`
//! (-1 for none, as for a tag's own list), written on declaration `decl`, hold one clang rejects -
//! clang's parser's first error, else the first once parsed, at clang's place - or else one the
//! builder refuses there, the first reported at its name.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def c_judged_attributes(var b : CTypes; var p : CParser; specs, id : int; decl : CAttrDecl) : bool {
    var error = (at = -1, what = "")
    c_each_declaration_attribute(p, specs, id) $(t) {
        let unparsed = error.at < 0 ? c_attribute_parse_error(p, t) : -1
        let unbound = error.at < 0 ? cleanup_unbound(b, p, t) : -1
        if (unparsed >= 0) {
            error = (at = unparsed, what = "expected string literal as argument of '{attribute_word(c_spelling(p.unit, t))}' attribute")
        } elif (unbound >= 0) {
            error = (at = unbound, what = "use of undeclared identifier '{c_spelling(p.unit, unbound)}'")
        }
    }
    var refused = -1
    var aliasing = false
    let file_scope = !decl.local && (decl.site == CAttrSite.FUNCTION || decl.site == CAttrSite.STATIC_OBJECT)
    var used = false
    c_each_declaration_attribute(p, specs, id) $(t) {
        used ||= attribute_word(c_spelling(p.unit, t)) == "used" && !(file_scope && c_attribute_after_definition(b, decl.name, "used"))
    }
    if (used && file_scope) {
        b.used_names |> insert(decl.name)
    }
    c_each_declaration_attribute(p, specs, id) $(t) {
        if (error.at < 0) {
            error = c_attribute_error(b, p, t, id, decl)
        }
        let word = attribute_word(c_spelling(p.unit, t))
        aliasing ||= word == "alias" || word == "weakref"
        let ignored = file_scope && c_attribute_after_definition(b, decl.name, word)
        let sectioned = !ignored && word == "section" && (decl.site == CAttrSite.FUNCTION || decl.site == CAttrSite.STATIC_OBJECT)
        let runs = sectioned && startup_section(p, t, is_msvc(b.tu.target))
        let refuses = !ignored && refused < 0 && c_attribute_verdict(c_spelling(p.unit, t), decl.site, decl.defined) == CAttrVerdict.REFUSE
        if (sectioned && file_scope) {
            // the latest declaration's section is the one clang emits the name in
            b.explicit_sections |> insert(decl.name)
            if (runs) {
                b.startup_sections[decl.name] = t
            } else {
                b.startup_sections |> erase(decl.name)
            }
        }
        if (refuses && reference_converts(b, p, t, decl)) {
            b.references[decl.name] = t
        } elif (refused < 0 && (refuses || (runs && !file_scope))) {
            refused = t
        }
    }
    if (error.at < 0) {
        error = redefinition_error(b, decl, aliasing)
    }
    if (error.at >= 0) {
        c_clang_error(b, c_where(p.unit, error.at), error.what)
        return false
    }
    return true if (refused < 0)
    refuse(b, p, refused, "the attribute '{c_spelling(p.unit, refused)}', which acts outside the C-IR,")
    return false
}

//! The value of integer literal spelling `s` (decimal, octal or hexadecimal, a suffix aside); -1 for
//! any other spelling.
def c_integer_literal(s : string) : int {
    let lower = to_lower(s)
    var end = length(lower)
    peek_data(lower) $(text) {
        while (end > 0 && (text[end - 1] == uint8('u') || text[end - 1] == uint8('l'))) {
            end--
        }
    }
    let digits = slice(lower, 0, end)
    let hex = starts_with(digits, "0x")
    let base = hex ? 16 : starts_with(digits, "0") && length(digits) > 1 ? 8 : 10
    var v = 0
    for (ch in hex ? slice(digits, 2) : digits) {
        let d = is_number(ch) ? ch - '0' : ch >= 'a' && ch <= 'f' ? ch - 'a' + 10 : 99
        return -1 if (d >= base || v > 0x7FFFFFF)
        v = v * base + d
    }
    return empty(digits) ? -1 : v
}


// the pool type specifier `at` names, a typedef name's, a `typeof` type name's, a struct's, union's
// or enum's; -1 with the error set for one the builder does not type
def private named_type(var b : CTypes; var p : CParser; at : int) : int {
    let n = p.ast.nodes[at]
    if (n.kind == CNode.SPEC_TYPEOF_TYPE) {
        return c_sugared(b, C_SUGAR_TYPEOF, c_type_name_type(b, p, n.a))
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
        return c_sugared(b, n.a, named) if (named >= 0 || !empty(b.err))
    }
    if (named < 0) {
        let why = b.untyped?[n.a] ?? ""
        let name = c_symbol_text(p.unit, n.a)
        refuse(b, p, n.tok, "the typedef name '{name}'", empty(why) ? "" : ": {why}")
    }
    return c_sugared(b, n.a, named)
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
        } elif (n.kind == CNode.SPEC_ATOMIC_TYPE) {
            refuse(b, p, n.tok, "an _Atomic type")
            return -1
        } elif (n.kind == CNode.SPEC_TYPEDEF_NAME || n.kind == CNode.SPEC_TYPEOF_TYPE || n.kind == CNode.SPEC_RECORD || n.kind == CNode.SPEC_ENUM) {
            named = named_type(b, p, at)
            return -1 if (named < 0)
        } elif (n.kind == CNode.SPEC_TYPEOF_EXPR) {
            named = c_sugared(b, C_SUGAR_TYPEOF, invoke(b.expr_type, b, p, n.a))
            return -1 if (named < 0)
        } elif (n.kind == CNode.SPEC_ALIGNAS_EXPR || n.kind == CNode.SPEC_ALIGNAS_TYPE) {
            refuse(b, p, n.tok, "an _Alignas alignment")
            return -1
        }
        at = n.next
    }
    return -1 if (!c_plain_attributes(b, p, specs, false, b.mode_applied))
    return named >= 0 ? c_spelled_qualified(b, named, qualifiers_of(p, specs)) : c_qualified(b, builtin_type(b, set), qualifiers_of(p, specs))
}

//! The pool type of declaration specifiers `specs` whose first declarator `d` stands at size site
//! `site`, named by token `tok` (`c_size_site`): a `typeof` type name's variable-length array is that
//! site's error at `tok`, as an array size of the declarator's own is; where the site takes the array
//! (a block's `static` pointer to it) or a function returns it, refused per the plan
//! (spec: docs/very-detailed-plan.md:33) at its size.
[arch(at="ARCHITECTURE_TYPES.md#c-types-declarators")]
def c_declared_specifier_type(var b : CTypes; var p : CParser; specs, d : int; site : CSizeSite; tok : int) : int {
    return c_specifier_type(b, p, specs) if (site == CSizeSite.TAKES_VLA || b.variable_sizes || !has_typeof_type(p, specs))
    b.variable_sizes = true
    let t = c_specifier_type(b, p, specs)
    b.variable_sizes = false
    return t if (t < 0 || !variably_modified(b, t))
    let holder = d >= 0 ? size_holder(b, p, d).holder : 0
    return c_specifier_type(b, p, specs) if (holder == 2 || (site == CSizeSite.STATIC_BLOCK && holder != 0))
    c_clang_error(b, c_where(p.unit, tok), size_site_error(site, holder))
    return -1
}

// whether list `specs` holds a `typeof` of a type name
def private has_typeof_type(p : CParser; specs : int) : bool {
    var at = specs
    while (at >= 0) {
        return true if (p.ast.nodes[at].kind == CNode.SPEC_TYPEOF_TYPE)
        at = p.ast.nodes[at].next
    }
    return false
}

// whether pool type `t` is an array of variable length, or a pointer or array reaching one
def private variably_modified(b : CTypes; t : int) : bool {
    var u = b.unqualified[t]
    while (b.pool[u].k == "array" || b.pool[u].k == "ptr") {
        return true if (b.pool[u].k == "array" && b.pool[u].count == C_VARIABLE_COUNT)
        u = b.unqualified[b.pool[u].k == "ptr" ? b.pool[u].to : b.pool[u].elem]
    }
    return false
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

//! Enter size site `site` at token `tok` for what is typed next; the site it leaves, which
//! `c_size_site_leave` restores.
def c_size_site(var b : CTypes; site : CSizeSite; tok : int) : tuple<site : CSizeSite; tok : int> {
    let was = (site = b.size_site, tok = b.size_site_tok)
    b.size_site = site
    b.size_site_tok = tok
    return was
}

//! Restore size site `was`, which `c_size_site` left.
def c_size_site_leave(var b : CTypes; was : tuple<site : CSizeSite; tok : int>) {
    b.size_site = was.site
    b.size_site_tok = was.tok
}

// what the type declarator `d` ends in holds - 0 for an array, 1 for a pointer, 2 for a function a
// declaration names - and whether GNU's fold reaches the array `d` is the element of: only through
// pointers and arrays of variable length, never through a function or an array of constant size
def private size_holder(var b : CTypes; var p : CParser; d : int) : tuple<holder : int; folds : bool> {
    var holder = 0
    var folds = true
    var variable = true
    var at = d
    while (at >= 0 && p.ast.nodes[at].kind != CNode.D_NAME) {
        let kind = p.ast.nodes[at].kind
        let next = p.ast.nodes[at].a
        if (kind == CNode.D_FUNCTION) {
            folds = false
            holder = next < 0 || is_end(p, next) ? 2 : 1
        } elif (kind == CNode.D_POINTER) {
            holder = 1
            variable = false
        } elif (kind == CNode.D_ARRAY) {
            var v = 0l
            variable = variable || (p.ast.nodes[at].b >= 0 && !invoke(b.fold, b, p, p.ast.nodes[at].b, v))
            folds = folds && variable
        }
        at = next
    }
    return (holder = holder, folds = folds)
}

// clang's error at size site `site` for a variable array size of a declarator ending in `holder`
// (`size_holder`)
def private size_site_error(site : CSizeSite; holder : int) : string {
    if (site == CSizeSite.FIELD) {
        return "fields must have a constant size: 'variable length array in structure' extension will never be supported"
    } elif (site == CSizeSite.STATIC_INIT) {
        return "initializer element is not a compile-time constant"
    } elif (site == CSizeSite.COMPOUND_LITERAL) {
        return "compound literal cannot be of variable-length array type"
    } elif (holder == 2 && site != CSizeSite.FILE_TYPEDEF) {
        return "function declaration cannot have variably modified type"
    }
    let what = holder == 0 ? "variable length array declaration" : "variably modified type declaration"
    return (site == CSizeSite.FILE_SCOPE || site == CSizeSite.FILE_TYPEDEF ? "{what} not allowed at file scope"
        : site == CSizeSite.EXTERN_BLOCK ? "{what} cannot have 'extern' linkage" : "{what} cannot have 'static' storage duration")
}

// the value into `v` of array size node `n` of array declarator `d` no integer constant expression
// gives, folded as GNU's extension folds it where the size site takes no variable-length array; false
// with clang's error at the site set where it does not fold or folds below 0, and where the site
// takes one (a block's `static` pointer to such an array)
[arch(at="ARCHITECTURE_TYPES.md#c-types-declarators")]
def private folded_at_site(var b : CTypes; var p : CParser; n, d : int; var v : int64&) : bool {
    let site = b.size_site
    return false if (site == CSizeSite.TAKES_VLA || b.variable_sizes || !empty(b.err))
    let shape = size_holder(b, p, p.ast.nodes[d].a)
    return false if ((site == CSizeSite.STATIC_BLOCK || site == CSizeSite.COMPOUND_LITERAL) && shape.holder != 0)
    var text = size_site_error(site, shape.holder)
    if (site != CSizeSite.STATIC_INIT && shape.folds) {
        b.folds_consts = true
        let folded = invoke(b.fold, b, p, n, v)
        b.folds_consts = false
        return false if (!empty(b.err))
        return true if (folded && v >= 0l)
        if (folded && (site == CSizeSite.FIELD || site == CSizeSite.FILE_TYPEDEF || site == CSizeSite.COMPOUND_LITERAL)) {
            text = "array size is negative"
        }
    }
    c_clang_error(b, c_where(p.unit, b.size_site_tok), text)
    return false
}

// whether array size node `n` has a floating type, with clang's error at the size (`BuildArrayType`)
def private size_not_integer(var b : CTypes; var p : CParser; n : int) : bool {
    var v = 0l
    var t = -1
    invoke(b.fold_type, b, p, n, v, t)
    return false if (t < 0 || b.pool[t].k != "float")
    c_clang_error(b, c_where(p.unit, p.ast.nodes[n].tok), "size of array has non-integer type '{b.pool[t].spell}'")
    return true
}

// the value of integer constant expression node `n` (C11 6.6) as an array size or index (`what`),
// through the unit's one evaluator (`fold`, `c_exprs.das`'s); -2 with the error set for any other
// expression (a variable-length array is out of scope, spec: docs/very-detailed-plan.md:33), which
// array declarator `d`'s size site folds or rejects first (`folded_at_site`), and for a value below 0
// or past 2^31 - 1
[arch(at="ARCHITECTURE_TYPES.md#c-types-declarators")]
def private constant_value(var b : CTypes; var p : CParser; n : int; what : string; d : int = -1) : int {
    var v = 0l
    b.in_array_size++
    let folded = invoke(b.fold, b, p, n, v) || (d >= 0 && !size_not_integer(b, p, n) && folded_at_site(b, p, n, d, v))
    b.in_array_size--
    return -2 if (!folded && !empty(b.err))
    if (!folded && b.variable_sizes) {
        return C_VARIABLE_COUNT
    } elif (!folded) {
        refuse(b, p, p.ast.nodes[n].tok, "an {what} other than an integer constant expression")
        return -2
    } elif (v < 0l || v > 2147483647l) {
        // queue row 131: a size clang takes past 2^31 - 1, folded or constant, up to the address space
        refuse(b, p, p.ast.nodes[n].tok, "an {what} below 0 or past 2^31 - 1")
        return -2
    }
    return int(v)
}

// the bytes of code point `c` in UTF-8 appended to `out`
def private put_utf8(var out : array<uint8>; c : int) {
    if (c < 0x80) {
        out |> push(uint8(c))
    } elif (c < 0x800) {
        out |> push(uint8(0xC0 | (c >> 6)))
        out |> push(uint8(0x80 | (c & 0x3F)))
    } elif (c < 0x10000) {
        out |> push(uint8(0xE0 | (c >> 12)))
        out |> push(uint8(0x80 | ((c >> 6) & 0x3F)))
        out |> push(uint8(0x80 | (c & 0x3F)))
    } else {
        out |> push(uint8(0xF0 | (c >> 18)))
        out |> push(uint8(0x80 | ((c >> 12) & 0x3F)))
        out |> push(uint8(0x80 | ((c >> 6) & 0x3F)))
        out |> push(uint8(0x80 | (c & 0x3F)))
    }
}

// the bytes between the quotes of a character or string literal spelling, escapes decoded as
// clang's literal parser decodes them (`pp_read_escape`), a universal character name as its UTF-8
// bytes; the C token reader has refused a literal with an escape error
def private literal_body(spelled : string; var out : array<uint8>) {
    peek_data(spelled) $(text) {
        let stop = length(text) - 1
        var i = 1
        while (i < stop) {
            let b = int(text[i])
            if (b != '\\') {
                out |> push(uint8(b))
                i++
                continue
            }
            var inscope diags : array<PpEscapeDiag>
            let esc = pp_read_escape(unsafe(addr<uint8 const?>(text[0])), i, stop, 0xFFul, false, diags)
            if (esc.ucn) {
                put_utf8(out, int(esc.value))
            } else {
                out |> push(uint8(esc.value))
            }
            i = esc.next
        }
    }
}

// the bytes between a raw string's `delimiter(` and `)delimiter`, its quote at `quote`, as written
// but a `\r\n`, which is the newline `\n` as clang's literal parser reads it; a lone `\r` stays
def private raw_body(spelled : string; quote : int; var out : array<uint8>) {
    peek_data(spelled) $(text) {
        var open = quote + 1
        while (int(text[open]) != '(') {
            open++
        }
        let close = length(text) - 1 - (open - quote)
        out |> reserve(length(out) + close - open - 1)
        for (i in range(open + 1, close)) {
            if (text[i] != '\r'u8 || i + 1 >= close || text[i + 1] != '\n'u8) {
                out |> push(text[i])
            }
        }
    }
}

//! Whether `spelled` is a wide string literal's spelling: `L`, `u` or `U`, raw or not.
def c_wide_string(spelled : string) : bool => starts_with(spelled, "L") || starts_with(spelled, "U") || (starts_with(spelled, "u") && !starts_with(spelled, "u8"))

//! The bytes of the plain, `u8` or raw (`R`, `u8R`) string literal or plain character constant
//! spelled `spelled`, appended to `out`: a raw one's as written between its delimiters, any other's
//! escapes decoded as clang's literal parser decodes them, a universal character name as its UTF-8
//! bytes; the C token reader has refused a literal with an escape error.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-literals")]
def c_string_bytes(spelled : string; var out : array<uint8>) {
    let dq = find(spelled, "\"")
    let sq = find(spelled, "'")
    let quote = sq < 0 || (dq >= 0 && dq < sq) ? dq : sq
    if (quote > 0 && starts_with(slice(spelled, quote - 1), "R")) {
        raw_body(spelled, quote, out)
    } else {
        literal_body(slice(spelled, quote), out)
    }
}

// the bytes a run of `count` adjacent string literals from token `first` makes, its NUL included
// (`c_string_bytes`); -2 with the error set for a wide literal
[arch(at="ARCHITECTURE_TYPES.md#c-types-arrays")]
def private string_bytes(var b : CTypes; var p : CParser; first, count : int) : int {
    var bytes : array<uint8>
    for (t in range(first, first + count)) {
        let spelled = c_spelling(p.unit, t)
        if (c_wide_string(spelled)) {
            refuse(b, p, first, "a wide string literal")
            return -2
        }
        c_string_bytes(spelled, bytes)
    }
    return length(bytes) + 1
}

//! Initializer list `init` is one `#embed` of more than one byte and nothing else, a trailing comma
//! aside: a character array takes it as its string.
[arch(at="ARCHITECTURE_INITS.md#c-inits-embed")]
def c_embed_string(p : CParser; init : int) : bool {
    let first = p.ast.nodes[init].a
    return false if (first < 0 || p.ast.nodes[first].op < 2)
    var count = 0
    var at = first
    while (at >= 0) {
        count++
        at = p.ast.nodes[at].next
    }
    return count == p.ast.nodes[first].op
}

//! The count an unsized array of pool type `elem` takes from initializer `init` (the node after a
//! declarator's `=`, or a compound literal's list): a string literal's bytes, braced alone or not
//! or a whole-list `#embed`'s bytes for a character array; a list's count by `init_count` (`c_inits.das`); -1 for no initializer;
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
    } elif (c_embed_string(p, init) && b.pool[elem].k == "int" && b.pool[elem].w == 8) {
        return p.ast.nodes[first].op
    }
    return invoke(b.init_count, b, p, init, elem)
}

// array declarator `d`'s size checked as clang's Sema checks it where it reads the declarator, a
// parameter's too: a constant below 0 is clang's error at the size, naming the declarator's name; one
// a prefix's end closes (`CParser.open_nodes`) clang has not read
def private size_not_negative(var b : CTypes; var p : CParser; d : int) : bool {
    let n = p.ast.nodes[d]
    var v = 0l
    b.in_array_size++
    let negative = !(n.b < 0 || n.op == 2 || key_exists(p.open_nodes, d) || !invoke(b.fold, b, p, n.b, v) || v >= 0l)
    b.in_array_size--
    return true if (!negative)
    let sym = c_declarator_name(p.ast, d)
    let what = sym >= 0 ? "'{c_symbol_text(p.unit, sym)}' declared as an array with a negative size" : "array size is negative"
    c_clang_error(b, c_where(p.unit, p.ast.nodes[n.b].tok), what)
    return false
}

//! The pool type declarator `d` gives `base`, C's inside-out reading; `adjust` makes an array or a
//! function at the end a pointer (a parameter, C11 6.7.6.3p7-8), the array never met; `init` is
//! the initializer that sizes an unsized array at the end. `old_style` holds the promoted
//! parameter types an identifier list's function type takes.
[arch(at="ARCHITECTURE_TYPES.md#c-types-declarators")]
def c_declarator_type(var b : CTypes; var p : CParser; base, d : int; adjust : bool; init : int = -1) : int =>
    declarator_type(b, p, base, d, adjust, init, -1)

// `c_declarator_type` with `made` the function declarator node that made `base`, -1 for none
def private declarator_type(var b : CTypes; var p : CParser; base, d : int; adjust : bool; init, made : int) : int {
    return base if (base < 0 || d < 0)
    let n = p.ast.nodes[d]
    if (n.kind == CNode.D_NAME) {
        return base
    } elif (n.kind == CNode.D_PAREN) {
        return -1 if (!c_plain_attributes(b, p, n.b, false, b.mode_applied))
        return declarator_type(b, p, base, n.a, adjust, init, made)
    } elif (n.kind == CNode.D_POINTER) {
        return -1 if (!no_pointer_mode(b, p, n.b) || !c_plain_attributes(b, p, n.b) || !no_atomic(b, p, n.b))
        return declarator_type(b, p, c_qualified(b, pointer(b, base), qualifiers_of(p, n.b)), n.a, adjust, init, -1)
    } elif (n.kind == CNode.D_ARRAY) {
        let last = is_end(p, n.a)
        return -1 if (!size_not_negative(b, p, d))
        if (last && adjust) {
            return -1 if (!no_atomic(b, p, n.c))
            return c_qualified(b, pointer(b, base), qualifiers_of(p, n.c))
        }
        if (n.op == 2) {
            refuse(b, p, n.tok, "a variable-length array")
            return -1
        }
        let count = n.b >= 0 ? constant_value(b, p, n.b, "array size", d) : last ? c_initializer_count(b, p, init, base) : -1
        return -1 if (count == -2)
        return declarator_type(b, p, array_of(b, base, count), n.a, adjust, init, -1)
    }
    var params : array<int>
    if (n.op == 2) {
        params := b.old_style
    }
    let param = n.op == 2 || c_is_void_list(b, p, n.b) ? -1 : n.b
    let marked <- c_pend(b, p, n.a, param)
    c_ir_open(b)
    let site = c_size_site(b, CSizeSite.TAKES_VLA, -1)
    let ok = prototype_params(b, p, param, params)
    c_size_site_leave(b, site)
    c_ir_close(b)
    c_unpend(b, marked)
    return -1 if (!ok || !returns_value(b, p, d, base, made))
    let f = function_of(b, base, params, n.op == 1)
    if (is_end(p, n.a) && adjust) {
        return pointer(b, f)
    }
    return declarator_type(b, p, f, n.a, adjust, init, d)
}

// false with clang's error at its parameter list's `(` when function declarator `d` returns `base`,
// a function or an array type - the one function declarator `made` made, else the specifiers' -
// as clang spells it: a typedef name's sugar as `'T' (aka '...')`
def private returns_value(var b : CTypes; var p : CParser; d, base, made : int) : bool {
    let k = b.pool[b.unqualified[base]].k
    return true if (k != "func" && k != "array")
    let proto = made < 0 || (p.ast.nodes[made].op != 2 && (p.ast.nodes[made].b >= 0 || c_is_void_list(b, p, p.ast.nodes[made].b)))
    let spelled = sugared(b, p, base, proto)
    let n = p.ast.nodes[d]
    let paren = n.a >= 0 ? declarator_end(p, n.a) + 1 : n.tok
    let what = k == "func" ? "function" : "array"
    c_clang_error(b, c_where(p.unit, paren), "function cannot return {what} type {spelled}")
    return false
}

//! False with clang's error at token `tok`, the name, when typedef name `sym` is bound in the innermost
//! scope to a type whose canonical type is not pool type `t`'s (C11 6.7p3: a typedef name declared again
//! in its scope names the same type); a pair clang spells that `clang_type_text` does not is refused as
//! clang's rejection.
def c_typedef_redefinition(var b : CTypes; var p : CParser; sym, t, tok : int) : bool {
    let prev = typedef_in_scope(b, sym)
    let was = c_canonical(b, prev)
    let now = c_canonical(b, t)
    return true if (prev < 0 || was == now)
    if (b.quals[was] != 0 || b.quals[now] != 0 || empty(clang_type_text(b, was, true)) || empty(clang_type_text(b, now, true))) {
        c_reject(b, p, tok, "a typedef redefinition with a different type")
    } else {
        let spelled = "{sugared(b, p, t)} vs {sugared(b, p, prev)}"
        c_clang_error(b, c_where(p.unit, tok), "typedef redefinition with different types ({spelled})")
    }
    return false
}

// the pool type typedef name `sym` names when its scope is the innermost one, else -1
def private typedef_in_scope(b : CTypes; sym : int) : int {
    let bound = b.typedefs?[sym] ?? -1
    return bound if (empty(b.marks))
    for (at in range(b.marks[length(b.marks) - 1], length(b.undo))) {
        return bound if (b.undo[at].sym == sym)
    }
    return -1
}

// pool type `t` quoted as clang spells it in a diagnostic: a typedef name's sugar as `'T' (aka '...')`
def private sugared(b : CTypes; var p : CParser; t : int; prototyped : bool = true) : string {
    let canonical = clang_type_text(b, t, prototyped)
    let sugar = b.sugar_of[t]
    return sugar >= 0 ? "'{c_symbol_text(p.unit, sugar)}' (aka '{canonical}')" : "'{canonical}'"
}

// the last token of declarator `d`: its name, or the bracket closing its parentheses, array or
// parameter list
def private declarator_end(p : CParser; d : int) : int {
    let n = p.ast.nodes[d]
    if (n.kind == CNode.D_NAME) {
        return n.tok
    } elif (n.kind == CNode.D_PAREN) {
        return closing(p, n.tok)
    } elif (n.kind == CNode.D_POINTER) {
        return n.a >= 0 ? declarator_end(p, n.a) : n.tok
    }
    return closing(p, n.a >= 0 ? declarator_end(p, n.a) + 1 : n.tok)
}

// the token closing the bracket token `t` opens
def private closing(p : CParser; t : int) : int {
    var depth = 0
    var at = t
    while (at < length(p.unit.toks)) {
        let k = p.unit.toks[at].kind
        depth += k == int(CTok.LPAREN) || k == int(CTok.LBRACKET) ? 1 : k == int(CTok.RPAREN) || k == int(CTok.RBRACKET) ? -1 : 0
        return at if (depth == 0)
        at++
    }
    return t
}

// the types of parameter list `param` pushed onto `params`, each bound in the open scope for the
// ones after it; false with the error set for one the builder does not type
def private prototype_params(var b : CTypes; var p : CParser; param : int; var params : array<int>) : bool {
    var at = param
    while (at >= 0) {
        let pt = c_param_type(b, p, at)
        return false if (pt < 0)
        params |> push(pt)
        let sym = c_declarator_name(p.ast, p.ast.nodes[at].b)
        if (sym >= 0) {
            c_ir_bind(b, sym, CId(t = pt, old_style = -1, name = c_symbol_text(p.unit, sym), automatic = true))
        }
        at = p.ast.nodes[at].next
    }
    return true
}

//! Mark pending (`CTypes.pending`) the name declarator `d` declares and those of parameter list
//! `param`, an identifier list's too: none is in scope before its own declarator ends (C11 6.2.1p4,
//! p7). The names not marked before are returned for `c_unpend`.
[arch(at="ARCHITECTURE_STATEMENTS.md#c-parameter-sizes")]
def c_pend(var b : CTypes; p : CParser; d, param : int) : array<int> {
    var marked : array<int>
    var at = param
    var sym = d >= 0 ? c_declarator_name(p.ast, d) : -1
    while (true) {
        if (sym >= 0 && !key_exists(b.pending, sym)) {
            b.pending |> insert(sym)
            marked |> push(sym)
        }
        break if (at < 0)
        let pn = p.ast.nodes[at]
        sym = pn.kind == CNode.IDENT_PARAM ? pn.a : c_declarator_name(p.ast, pn.b)
        at = pn.next
    }
    return <- marked
}

//! Unmark the names `c_pend` marked.
def c_unpend(var b : CTypes; marked : array<int>) {
    for (sym in marked) {
        b.pending |> erase(sym)
    }
}

//! The size expression node of the array declarator a parameter's declarator `d` adjusts to a
//! pointer, its outermost bound; -1 for none.
[arch(at="ARCHITECTURE_STATEMENTS.md#c-parameter-sizes")]
def c_parameter_size(p : CParser; d : int) : int {
    var at = d
    while (at >= 0 && p.ast.nodes[at].kind != CNode.D_NAME) {
        let n = p.ast.nodes[at]
        return n.b if (n.kind == CNode.D_ARRAY && is_end(p, n.a))
        at = n.a
    }
    return -1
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
    let base = c_specifier_type(b, p, specs)
    return c_declarator_type(b, p, is_end(p, d) ? adjusted_base(b, base) : base, d, true)
}

//! The adjusted pool type of parameter node `param`: an array or a function is a pointer.
def c_param_type(var b : CTypes; var p : CParser; param : int) : int {
    let n = p.ast.nodes[param]
    let decl = CAttrDecl(site = CAttrSite.PARAMETER)
    return -1 if (!c_plain_attributes(b, p, n.c, true, true) || !c_judged_attributes(b, p, n.a, -1, decl) || !c_judged_attributes(b, p, n.c, -1, decl))
    let applied = b.mode_applied
    b.mode_applied = true
    let t = c_parameter_type(b, p, n.a, n.b)
    b.mode_applied = applied
    return c_moded(b, p, n.a, n.c, n.b, t)
}

//! The pool type of type-name node `t` (C11 6.7.7).
def c_type_name_type(var b : CTypes; var p : CParser; t : int) : int {
    b.in_type_name++
    let nested = b.in_array_size > 0 && b.size_site != CSizeSite.TAKES_VLA && !b.variable_sizes
    let folds_consts = b.folds_consts
    b.variable_sizes = b.variable_sizes || nested
    b.folds_consts = b.folds_consts && !nested
    let base = c_specifier_type(b, p, p.ast.nodes[t].a)
    let typed = c_declarator_type(b, p, base, p.ast.nodes[t].b, false)
    b.variable_sizes = b.variable_sizes && !nested
    b.folds_consts = folds_consts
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
            let overload = b.overloadable_at?[sym] ?? -1
            if (overload >= 0) {
                refuse(b, p, overload, "the attribute '{c_spelling(p.unit, overload)}', which acts outside the C-IR,")
            } else {
                refuse(b, p, tok, "a redeclaration of '{c_symbol_text(p.unit, sym)}' whose type differs from the earlier one's", " (its composite type waits for the Aggregates phase)")
            }
            return -1
        }
    }
    b.prior[sym] = result
    b.prototyped[sym] = proto || prev_proto
    return result
}

