options gen2

module dumper_a public

require strings
require math
require daslib/strings_boost
require daslib/fio
require daslib/json_boost
require crt
require cbind
require daslib/safe_addr
require daslib/algorithm
require daslib/cmp
require cir
require bit_units
require macro_sites
require dumper_inputs public
require ../frontend/c_defines.das

//! Dumper A: `clang -ast-dump=json` normalized into C-IR. Fails closed: the first construct it
//! cannot represent exactly stops the dump with a location in `error`.

// one field of a record as libclang lays it out; `spelling` is the canonical type spelling,
// the same text the JSON dump desugars the field's type to
struct ClangField {
    name : string
    loc_key : string
    spelling : string
    bit_off : int64
    bit_w : int
    is_bitfield : bool
    // the record definition the field's type names through pointers and arrays, -1 for none:
    // two unnamed records one macro expansion spells share their spelling
    record : int = -1
}

// one record definition of the translation unit with clang's size, alignment and fields,
// keyed by its canonical spelling (`struct X`, `struct (unnamed at f:l:c)`) and its location;
// a tag defined again keeps the dump's spelling in `c_spelling` and takes a numbered one
struct ClangRecord {
    spelling : string
    c_spelling : string
    block_scope : bool
    // defined in a function's parameter list, a scope that ends with the declarator
    prototype_scope : bool
    at : CirLoc
    is_union : bool
    size : int64
    align : int64
    fields : array<ClangField>
}

// one enum definition of the translation unit, keyed like a record; `underlying_*` describe
// the integer type clang chose for it
struct ClangEnum {
    spelling : string
    c_spelling : string
    items : array<CirEnumItem>
    underlying_w : int64
    underlying_signed : bool
}

// an enum constant the source spells, by its enum's spelling
struct ClangEnumRef {
    item : string
    enum_spelling : string
    // the key of the enum's definition, which names it where blocks define its tag again
    enum_key : string
}

def private is_constant(r : ClangEnumRef) : bool => !empty(r.item)

// the instances of one table family at each key (`instance_key`, `node_instance_key`): the
// cursors the libclang walk meets there, a repeat visit of one cursor dropped, kept for a later
// lookup of a cursor's key, and the visit index of each key's i-th instance in translation-unit
// order (`order_instances`); and the dump's nodes of the family, each node id numbered once in tree order at its key;
// beside each cursor its place in an initializer list holding a designation (`object_place`), "" outside one
struct InstanceSet {
    cursors : table<string; array<CXCursor>>
    places : table<string; array<string>>
    order : table<string; array<int>>
    node_ordinals : table<string; int>
    node_counts : table<string; int>
}

// an `offsetof(T, f)` as libclang sees it: the type as the source spells it and the member; `path`
// when the designator is more than one member (`a.b`, `arr[2]`); `value` clang's fold of a path,
// where `valued`
struct ClangOffsetof {
    type_text : string
    member : string
    path : bool
    valued : bool
    value : int64
}

// a macro use on a `#pragma` line: the offset past its name and arguments, and the pragma text it
// expands to
struct PragmaLineUse {
    stop : int
    text : string
}

struct Dumper {
    tu : CirTu
    layout : LayoutMemo
    error : string
    cur_file : string
    cur_line : int
    type_index : table<string; int>
    tu_prefix : string
    c_path : string
    // the canonical program root (the sidecar's `program_root`, else the main file's directory)
    // with a trailing `/`: a declaration in a file under it belongs to the program
    program_dir : string
    // the own libc headers' folder, canonical with a trailing `/`: a file under it is external
    // though it lies under `program_dir`
    own_headers_dir : string
    // every record and enum definition of the unit as the layout guard compares it
    layouts : LayoutSet
    // where each enum of `enum_by_loc` is defined, for the guard's message
    enum_ats : table<string; CirLoc>
    // each file name the dump or libclang spells, made canonical
    canonical_files : table<string; string>
    // how clang, run from the program root, names the unit's files against the names the
    // converter reads them by (`clang_name`)
    clang_names : ClangNames
    linkage_names : table<string; string>
    current_fn : string
    literal_refusals : table<uint64; tuple<what : string; at : CirLoc>> // per compound literal node dumped (by its address) that das places short of its alignment, the error and its place, given where its address escapes
    unevaluated : int // the depth of `sizeof` and `_Alignof` operands being dumped, which place no object a run observes
    index_base : bool // the next decay dumped is a subscript's or an arrow's base, which lets no literal's address escape
    // the C-IR name of every declaration of the program by clang's declaration id: a reference
    // binds by the id clang resolved, never by its spelling, so a local hiding a static keeps
    // its own binding (`docs/probe-findings.md` F47)
    decl_names : table<string; string>
    // the hoisted names of static locals taken so far
    hoisted_names : table<string>
    // clang's implicit declaration of a library function by declaration id: its type spelling
    library_decls : table<string; string>
    // a library function the unit redeclares with another result (`int strlen(char *)`, C99
    // 6.2.7's undefined behaviour): the library's result type a call returns before C's
    // conversion to the declared one
    library_results : table<string; int>
    // the wrapper standing for each such function's value (`library_value`)
    library_wrappers : table<string; string>
    // those declared without a prototype, whose value has no parameters to pass on
    library_unprototyped : table<string>
    // the callee of a call is being dumped: a library function's name there is a call, not a value
    dumping_callee : bool
    // every file-scope name the unit's dump declares (a system header's included, so a libc
    // function the unit calls), and every parameter and local of the function being dumped: a
    // hoisted local static's name passes both
    file_scope_names : table<string>
    fn_all_locals : table<string>
    // the names the current function's block-scope `extern` declarations and prototypes declare
    fn_extern_names : table<string>
    records : array<ClangRecord>
    record_by_spelling : table<string; int>
    // the tags defined more than once (`struct T` at file scope and again in a block), the
    // file-scope definition of each, and the block scopes the walk is in, innermost last, each
    // binding such a tag to the record a block defines (`scoped_record`)
    shared_tags : table<string>
    file_record_by_tag : table<string; int>
    tag_scopes : array<table<string; int>>
    // the scopes below this index are set aside while a file-scope record's fields are read
    tag_floor : int
    // after a tag's second definition, the record each expression's type names by that tag, by
    // the key of the expression's first token (libclang's answer: `s1.x` in a block that hides
    // `s1`'s tag is the outer record's), -1 where two expressions there disagree; and the key of
    // the expression whose type is being read
    expr_records : table<string; table<string; int>>
    expr_key : string
    // where the first token's expressions disagree (a file included in two blocks of one
    // function), the record each one names by its site and ordinal (`expr_sites`), and the node
    // id of the expression whose type is being read
    expr_site_records : table<string; table<string; int>>
    expr_node : string
    // the same for a block variable's declared type, which names a statement expression's record
    // outside its block when a `typeof` spells it (`decl_records`, `scoped_record`)
    decl_records : table<string; table<string; int>>
    decl_key : string
    // the same for the type operand of a `sizeof` or an `_Alignof`, keyed by the operator's first
    // token: the tag names the record in scope where the operand spells it, which a definition
    // later in the same statement does not reach (C99 6.2.1p7)
    operand_records : table<string; table<string; int>>
    operand_key : string
    // the names of the program's functions and variables, which a numbered tag avoids: das
    // spells a record's constructor as a call of its name
    unit_names : table<string>
    // the declaration statement being dumped declares a tag and nothing else (`struct T;`)
    lone_tag_decl : bool
    record_by_loc : table<string; int>
    record_instances : InstanceSet
    // the record of the member whose type is being read (a record's field, a member expression's
    // type), which names it by a spelling another record of one macro expansion shares; and the
    // record each member names by the dump's id of its `FieldDecl` (`note_member_records`)
    member_record : int
    member_records : table<string; int>
    // libclang's canonical spelling of each typedef name, a file-scope declaration's where the
    // name has one; the names two declarations give two types (`typedef T T2, *T` in a block
    // under a file-scope `T`), the canonical spelling of each declaration by its key and by its
    // JSON id, and the spellings the block scopes bind a shared name to, which a tag scope holds
    // as `typedef <name>` (`typedef_canonical`)
    typedef_spellings : table<string; string>
    file_typedefs : table<string>
    shared_typedefs : table<string>
    typedef_by_loc : table<string; string>
    typedef_instances : InstanceSet
    typedef_by_id : table<string; string>
    block_typedefs : array<string>
    // libclang's canonical spelling of each program expression whose type names a shared
    // typedef or spells a `typeof`, by its site (its scope, the key of its first token and its
    // spelling) and its ordinal among the site's expressions in tree order, and how many each
    // site holds (`note_typed_exprs`); the dump's sites and ordinals of each such expression by
    // node id, and how many each site holds there (`number_typed_exprs`). A site's scope is the
    // keys of every declaration and statement enclosing it, its function's first
    expr_typedefs : table<string; string>
    expr_counts : table<string; int>
    expr_sites : table<string; tuple<site : string; ordinal : int>>
    expr_dump_counts : table<string; int>
    anon_spellings : table<string; string>
    enums : array<ClangEnum>
    enum_by_spelling : table<string; int>
    enum_by_loc : table<string; int>
    enum_instances : InstanceSet
    enum_ref_by_loc : table<string; ClangEnumRef>
    enum_ref_instances : InstanceSet
    enum_dims_by_loc : table<string; array<ClangEnumRef>>
    // the `offsetof` expressions the dump holds a node of, at each key and by instance key: one
    // macro expansion can spell two (both keyed at the expansion site and at stddef.h's
    // `__builtin_offsetof`)
    offsetofs_by_loc : table<string; array<ClangOffsetof>>
    offsetof_by_instance : table<string; ClangOffsetof>
    offsetof_instances : InstanceSet
    // how many initializer lists enclose the cursor libclang's walk is at, and whether the
    // outermost of them holds a designation
    init_lists : int
    designated_list : bool
    // the outermost list holding a designation the walk is in (0 outside one), its count, the
    // place in it of the item being walked and the item's position in its list's items
    // (`walk_designated_list`), each list's items in source order, and the lists with an item whose
    // place the designators do not give
    object_list : int
    object_lists : int
    object_path : string
    object_item : int
    list_items : table<int; array<PlacedItem>>
    unplaced_lists : table<int>
    // the walk is under a designation's index expressions (`designated_value`) or the expressions
    // of a type a cursor spells (`in_type_operand`), which the dump holds no node of
    unwritten_exprs : int
    // the text of each file a macro expansion names, read on first use, and one past the offset
    // of the object-like macro expansion whose node the dump is in (0 outside one)
    macro_texts : table<string; string>
    macro_in : int64
    // one past the offset each end of the enclosing expression's range expands from: a node that
    // shares an end's expansion with its parent is a piece of the parent's macro, never the whole
    parent_begin : int64
    parent_end : int64
    // clang's answer to each `__builtin_constant_p` call by its key (`register_constant_p`): 1 or
    // 0, or `CONSTANT_P_NESTED` or `CONSTANT_P_SPLIT` for a call the conversion refuses; at a split
    // key each call's answer by its instance
    constant_p_by_loc : table<string; int>
    constant_p_by_instance : table<string; int>
    constant_p_instances : InstanceSet
    // libclang's canonical spelling of each `typeof (...)` a declaration or a cast of the program
    // spells, by clang's spelling of it; "" where two of one spelling name different types
    typeof_spellings : table<string; string>
    // libclang's canonical spelling of each declaration's type that spells a `typeof`, by the
    // declaration's key and its type's spelling; "" where two there name different types
    typeof_decls : table<string; string>
    // libclang's canonical types of the `typeof` operands of each `sizeof` or `_Alignof` type
    // operand by the operator's key, in source order, one per line; "?" where two there differ;
    // and by the operator's instance key (`trait_instances`)
    typeof_operands : table<string; string>
    // the key of the type operand being read, for `typeof_operands`
    operand_site : string
    // the type of the initializer list about to be read, its object's, for `node_type`: clang's
    // semantic form holds lists the source's braces do not, which libclang's walk never numbers
    list_type : int = -1
    // the names `typeof_name` gives canonical spellings under a declarator
    typeof_names : table<string; string>
    // the text of each source file `follows_typeof` reads, by its name
    source_texts : table<string; string>
    // the type being read is the operand of a `sizeof`, an `_Alignof` or a `va_arg`, a place the
    // libclang pass reads no type of: a `typeof` there is never resolved by its spelling
    type_operand : bool
    // clang's value of each `sizeof`-like expression it folds, by its key (`register_trait_value`):
    // GNU `__alignof` reads it; the keys where two instances differ, and each instance's value
    trait_by_loc : table<string; int64>
    // the cursor tree of each static-storage initializer with clang's folds, by its variable's
    // instance (`register_static_folds`); the variables each walk has met at each key; the instance
    // of the variable whose initializer is being dumped, empty outside one; the fold each of its
    // nodes is paired with, by address (`pair_folds`), and how many nodes the dump has met there
    // that need a fold and have none, which the nearest paired node enclosing them takes
    fold_trees : table<string; array<FoldNode>>
    node_folds : table<uint64; PairedFold>
    fold_pending : int
    // the value each node the dump keeps or writes in the initializer being dumped, or in the
    // function statement being dumped (a direct read of a `const` scalar local, `read_fold`), holds,
    // by its address (`static_fold`)
    static_values : table<uint64; ContextValue>
    static_vars_met : table<string; int>
    // the instances of `fold_trees` in the order the unit's walk registered them
    fold_order : array<string>
    static_vars_dumped : table<string; int>
    static_var : string
    // the automatic variables with an initializer each walk has met at each key, and the instances
    // whose initializer clang emits as its fold (`register_local_folds`)
    local_vars_met : table<string; int>
    local_vars_dumped : table<string; int>
    local_constants : table<string>
    // clang's fold of each direct read of a `const` scalar local, by the variable's declaration id,
    // where das computes its initializer to another value (`note_read_fold`)
    local_read_folds : table<string; ContextValue>
    // clang's fold of each direct read of every `const` scalar local whose initializer clang emits
    // as its fold, by the variable's declaration id: a constant operand (`invalid_operation_fold`)
    local_const_values : table<string; ContextValue>
    // the function being dumped computes in constrained floating point (`fn_constrained`)
    fp_constrained : bool
    fenv_round : bool
    // the main file or an included program file spells `FENV_ROUND` (`register_condition_folds`);
    // each full expression's tree of condition folds by its site and index, the site's count, the
    // sites of each function, and the dump's count at each site; the value each joined node is
    // written as, by its address (`condition_fold`)
    condition_gate : bool
    condition_trees : table<string; array<CondNode>>
    // the trees of a function of internal linkage reading a later initializer, as clang generates it
    // at its definition, and whether the function being dumped carries a `used` attribute
    condition_used_trees : table<string; array<CondNode>>
    condition_used : bool
    condition_counts : table<string; int>
    condition_sites : table<string; array<string>>
    condition_dump_counts : table<string; int>
    condition_folds : table<uint64; int64>
    // the function whose conditions are registered has external linkage (`extern inline` included),
    // which clang generates at its definition; the variable definitions with an initializer the walk met, by
    // location (`reads_later_definition`)
    condition_eager : bool
    initialized_vars : table<string; array<CXCursor>>
    // a fold the evaluator refused, as it does any under `#pragma STDC FENV_ACCESS ON`
    static_fold_missed : bool
    trait_splits : table<string>
    trait_by_instance : table<string; int64>
    trait_instances : InstanceSet
    // clang's fold of each call of a copysign or quiet-comparison builtin by its key
    // (`register_fp_call_fold`); the keys whose instances fold apart, each instance's fold, and the
    // instances
    fp_call_by_loc : table<string; ContextValue>
    fp_call_splits : table<string>
    fp_call_by_instance : table<string; ContextValue>
    fp_call_instances : InstanceSet
    // clang's value of each case label's ends and of a plain label's source before its conversion
    // to the controlling type, by its site (its function and the key of its first token) and its
    // ordinal among the site's labels in tree order, and how many labels each site holds
    // (`register_case_values`); the dump's site and ordinal of each label of the function being
    // dumped by node id, how many labels each site holds there, and the function's name
    case_values : table<string; CaseValue>
    case_counts : table<string; int>
    case_ordinals : table<string; tuple<site : string; ordinal : int>>
    case_dump_counts : table<string; int>
    case_fn : string
    // the labels whose fold needs Sema's constant-context answer of a `__builtin_constant_p` under
    // a builtin `context_value` does not compute, by ordinal (`refold_case_labels`); each
    // function's label ordinals in walk order, which the walks over the preprocessed text pair
    // their labels by; the walk under way (`REFOLD_*`), the labels it has met per function, and
    // the calls its `REFOLD_NOTE` walk notes
    case_refolds : table<string>
    fn_cases : table<string; array<string>>
    refold_pass : int
    refold_met : table<string; int>
    refold_calls : array<CaseRewrite>
    // the text of each file that spells a `__builtin_types_compatible_p`, "" for any other file
    // (`spells_types_compatible`)
    trait_texts : table<string; string>
    // the same for `__builtin_va_arg` (`in_type_operand`)
    va_arg_texts : table<string; string>
    // the labels of the function being dumped, by the id a GotoStmt names
    label_names : table<string; string>
    // the typedef names whose declaration reaches clang's implicit `__builtin_va_list`, and the
    // names of every other typedef, from the libclang pass; a name in both is declared each way
    // in some scope (`va_word`)
    va_names : table<string>
    other_names : table<string>
    // the JSON ids of the typedef declarations that reach the builtin, which a node's type
    // names as `typeAliasDeclId`
    va_ids : table<string>
    // the JSON ids of the typedef declarations whose type carries `__attribute__((aligned(N)))`,
    // their own or one down their chain (an array's element too), to clang's alignment (N, 16 for a
    // bare one; 0 where only a spelled name reaches one), and their names to the same, 0 where two
    // declarations of one name differ
    aligned_ids : table<string; int>
    aligned_names : table<string; int>
    // the macro names clang spells in a type in place of the calling convention they expand to
    // (wasm3's `vectorcall` for `__attribute__((preserve_none))`), from its `MacroQualifiedType`s
    convention_macros : table<string>
    // the bytes of clang's JSON dump
    json_bytes : int64
    // the libclang passes over the unit and the file copies of the entry statements' overlay: one
    // pass and none for a unit whose definitions have no variably modified parameter
    // (`redump_with_entries`)
    libclang_passes : int
    entry_overlays : int
    // clang's text dump of the unit, run at most once and only for a `#pragma clang section` whose
    // operands give no name (`dumped_section_name`): its arguments, the runs and the implicit
    // section names it gives, by the declaration's spelling place and the attribute's kind
    text_dump_args : array<string>
    text_dumps : int
    text_sections : table<string; string>
    // libclang's macro definitions and expansions, and the function-like expansions found in the
    // dump (`macro_sites.das`)
    fn_macros : MacroIndex
    // why the conversion refuses each asm statement by its key (`register_asm`), "" for a barrier
    asm_by_loc : table<string; string>
    // the names the program defines (a function with a body, a variable with no `extern` or
    // with an initializer): a `weak` attribute is dropped only on one of these
    defined_names : table<string>
    // the file-scope statics clang does not emit: no declaration marks them `used` and the unit
    // odr-uses them nowhere
    unemitted_names : table<string>
    // the section name each declaration with a `section` attribute names, by its key, as clang
    // printed it (`register_section`)
    section_by_decl : table<string; string>
    // the pragma text (`_Pragma` operands destringized, one per line) of each macro expansion a
    // `_Pragma` comes from, by the file and offset of its name (`register_pragma_macro`), and the
    // text of the latest definition of each macro that spells a `_Pragma`, by its name
    pragma_by_use : table<string; string>
    pragma_defs : table<string; string>
    // the text of the latest definition of each macro, its name first, by its name, and the text
    // each macro use on a `#pragma` line expands to, by the file and offset of its name
    // (`register_pragma_line_use`)
    macro_bodies : table<string; string>
    pragma_line_uses : table<string; PragmaLineUse>
    // the key of the last file-scope declaration of each name that writes a `section` attribute:
    // clang places the object in that declaration's section, a later one without one inheriting it
    section_decl_of : table<string; string>
    // the records whose definition the dump's walk never meets, by index into `records`: an
    // external file's the program reaches a member, a variable or the size of (`struct tm`,
    // `struct lconv`), since the walk skips its file, and one a `typeof`, a `sizeof`, a cast or a
    // compound literal defines in a block; each is anchored where it is first interned
    anchored_at_use : table<int>
    // how many statement expressions the libclang walk stands in
    stmt_exprs : int
    // the enums anchored where they are first interned, as `anchored_at_use`'s records
    enums_at_use : table<int>
    // where each record `anchor_unwalked` anchors is defined, for the tag scope its block opens
    unwalked_at : array<UnwalkedAt>
    // the helpers each file's copy appends after a definition's `}` (`register_entry_sizes`), by
    // the file's path; in the re-dump, each helper's node by its name, and the pass flag
    entry_sizes : table<string; array<EntrySize>>
    @do_not_delete entry_helpers : table<string; JsonValue?>
    entry_pass : bool
    // in the re-dump, the overlay YAML it reads its entry statements' text through and the folder
    // of the overlay's copies, removed when the dump ends
    entry_overlay : string
    entry_dir : string
    // in the re-dump, the outer bound each helper must print, by the helper's name
    entry_bounds : table<string; EntryBound>
    // the places (`path|offset`) past a `}` that two definitions of sizes share: a file the unit
    // includes more than once (`register_entry_sizes`)
    entry_twice : table<string>
    // the canonical type of each parameter of a sized definition, by its helper's name and the
    // parameter's (`check_entry_bound`)
    entry_param_types : table<string; string>
    // in the re-dump, the index each copied file's helpers carry in their names, by the name clang
    // gives the file, and the text each helper takes in its copy
    entry_files : table<string; int>
    entry_spans : array<EntrySpan>
}

// a token of a parameter's size: its offset in the helper's size text, its length and its place
// in the source
struct EntryToken {
    at : int
    len : int
    line : int
    col : int
}

// the columns `from` up to `to` a helper takes on line `line` of file `file`'s copy, and the
// column there of each token of its two copies of the size, the source's token by its index
struct EntrySpan {
    file : string
    line : int
    from : int
    to : int
    cols : array<int>
    tokens : array<EntryToken>
}

// a variably modified parameter's outer bound as clang prints it, and its size's place
struct EntryBound {
    bound : string
    at : CirLoc
    effect : bool
}

// a helper the overlay's copy appends: the offset just past the definition's `}`, the offset of
// its parameter's name in the source, its text after its name, the name clang gives the file, the
// size's tokens and the offsets in `text` of the size's two copies (the bound's, the body's)
struct EntrySize {
    at : int
    param_at : int
    text : string
    name : string
    tokens : array<EntryToken>
    bound_at : int
    body_at : int
    // the definition's function, which names it in the overlay writer's internal error
    fn_name : string
    // whether the size may have an effect (`cursor_has_effect`), and its place
    effect : bool
    size_at : CirLoc
}

// the expansion site of a record defined outside a declaration statement, by index into `records`
struct UnwalkedAt {
    file : string
    offset : int64
    ridx : int
}

// location `at` of the re-dump as the source has it: a column inside a helper's text is the place
// of the size's token it lies in, or follows (the size's first token before any); a column past
// helpers on its line has their lengths taken off; every other location is the source's own. The
// re-dump's locations enter the dumper here: a node's (`loc_of`), a cursor's (`cursor_loc`) and a
// diagnostic's (`diagnostic_text`); offsets and the keys built from them stay the copy's
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private source_place(d : Dumper; at : CirLoc) : CirLoc {
    var moved = 0
    for (span in d.entry_spans) {
        continue if (span.file != at.file || span.line != at.line || at.col < span.from)
        if (at.col >= span.to) {
            moved += span.to - span.from
            continue
        }
        continue if (empty(span.cols))
        var mark = 0
        for (col, idx in span.cols, count()) {
            if (col <= at.col) {
                mark = idx
            }
        }
        let tok = span.tokens[mark % length(span.tokens)]
        let past = at.col - span.cols[mark]
        return CirLoc(file = at.file, line = tok.line, col = tok.col + (past < tok.len ? past : 0))
    }
    return moved == 0 ? at : CirLoc(file = at.file, line = at.line, col = at.col - moved)
}

def private fail(var d : Dumper; what : string; at : CirLoc) {
    if (empty(d.error)) {
        d.error = "{at.file}:{at.line}:{at.col}: {what}"
    }
}

def private node_kind(js : JsonValue?) : string => js?["kind"] ?? ""

def private is_present(v : JsonValue?) : bool => v != null && !(v is _null)

def private child_count(js : JsonValue?) : int {
    let inner = js?["inner"]
    return inner != null && inner is _array ? length(inner as _array) : 0
}

def private has_loc(js : JsonValue?) : bool => is_present(js?["loc"])

// a location as the dump reports it: the expansion site of a macro-produced node, else its own
def private loc_given(js : JsonValue?) : JsonValue const? {
    let given = has_loc(js) ? js?["loc"] : js?["range"]?["begin"]
    return is_present(given?["expansionLoc"]) ? given?["expansionLoc"] : given
}

// a node's location: `complete_locs` gave every valid location its file and line; an invalid
// one (`{}`, a builtin's) takes the last valid one's; a re-dump's as the source has it (`source_place`)
def private loc_of(var d : Dumper; js : JsonValue?) : CirLoc {
    let at = loc_given(js)
    if (is_present(at?["file"])) {
        d.cur_file = at?["file"] ?? ""
        d.cur_line = int(at?["line"] ?? 0l)
    }
    let place = CirLoc(file = d.cur_file, line = d.cur_line, col = int(at?["col"] ?? 0l))
    return empty(d.entry_spans) ? place : source_place(d, place)
}

// the file and line clang last wrote, the state it omits a repeating `file` and `line` against
struct LocState {
    file : string
    line : int64
}

// one location without a `spellingLoc` split: the state clang compared it against moves on, and
// a `file` or `line` clang omitted is written back from it
def private complete_bare(var at : JsonValue?; var last : LocState&; names : ClangNames) {
    if (!is_present(at?["offset"])) {
        return
    }
    if (is_present(at?["file"])) {
        last.file = clang_name(names, at?["file"] ?? "")
        (at as _object)["file"] = JV(last.file)
        last.line = at?["line"] ?? 0l
        return
    }
    if (is_present(at?["line"])) {
        last.line = at?["line"] ?? 0l
    } else {
        (at as _object)["line"] = new JsonValue(value <- JsValue(_longint = last.line))
    }
    (at as _object)["file"] = JV(last.file)
}

def private complete_loc(var at : JsonValue?; var last : LocState&; names : ClangNames) {
    if (is_present(at?["spellingLoc"])) {
        complete_bare(at?["spellingLoc"], last, names)
        complete_bare(at?["expansionLoc"], last, names)
    } else {
        complete_bare(at, last, names)
    }
}

// clang writes a location's `file` and `line` only where they differ from the last location it
// wrote, over every location of the dump in print order: a node's `loc` (a macro-produced one as
// its `spellingLoc`, then its `expansionLoc`), its `range.begin` and `range.end`, then its
// children, `array_filler` before `inner`; an `includedFrom` file is not part of that state.
// This walk writes the omitted values back, so every valid location names its own file and line,
// each file by the name `names` reads it by
[arch(at="ARCHITECTURE_DUMPER.md#file-policy")]
def private complete_locs(var js : JsonValue?; var last : LocState&; names : ClangNames) {
    if (!(js is _object)) {
        return
    }
    complete_loc(js?["loc"], last, names)
    complete_loc(js?["range"]?["begin"], last, names)
    complete_loc(js?["range"]?["end"], last, names)
    for (key in fixed_array("array_filler", "inner")) {
        var kids = js?[key]
        if (kids is _array) {
            for (kid in kids as _array) {
                complete_locs(kid, last, names)
            }
        }
    }
}

// the record definitions of the program through libclang, nested ones included, under the
// same target and dialect flags as the JSON dump; the pass is the layout read-out of
// docs/very-detailed-plan.md section 4.1
def private register_record(var d : Dumper; var c : CXCursor) {
    // a block-scoped record is visited under its statement and again under the variable's type;
    // two inclusions of one file, or one macro expansion, define two at one location
    let key = instance_key(d, d.record_instances, c)
    if (key_exists(d.record_by_loc, key)) {
        return
    }
    var ct = clang_getCursorType(c)
    let is_union = clang_getCursorKind(c) == CXCursorKind.UnionDecl
    // libclang spells an anonymous record by its typedef name alone (`thinker_t`) where the
    // JSON dump keeps the tag (`struct thinker_t`); the dump's spelling is the key
    let raw = unscoped_spelling(string(clang_getTypeSpelling(ct)))
    let tagged = raw |> starts_with("struct ") || raw |> starts_with("union ")
    var rec = ClangRecord(spelling = tagged ? raw : (is_union ? "union " : "struct ") + raw, is_union = is_union, size = clang_Type_getSizeOf(ct), align = clang_Type_getAlignOf(ct), block_scope = in_block_scope(c), prototype_scope = in_prototype_scope(c), at = cursor_loc(d, c))
    rec.c_spelling = rec.spelling
    // an unnamed record is spelled by its expansion location, which a macro shares
    let unnamed = find(rec.spelling, "(anonymous ") >= 0 || find(rec.spelling, "(unnamed ") >= 0
    clang_visitChildren(c) $(var fc, _fp) {
        let fk = clang_getCursorKind(fc)
        if ((fk == CXCursorKind.StructDecl || fk == CXCursorKind.UnionDecl) && clang_isCursorDefinition(fc) != 0u) {
            register_record(d, fc)
            let inner_key = instance_key(d, d.record_instances, fc)
            let inner = d.record_by_loc?[inner_key] ?? -1
            if (inner >= 0 && clang_Cursor_isAnonymousRecordDecl(fc) != 0u) {
                // an anonymous member: libclang visits its record, never the implicit field
                let bit_off = anonymous_offset(d, ct, inner)
                if (bit_off < 0l) {
                    fail(d, "anonymous member of `{rec.spelling}` exposes no field name; not dumped yet", cursor_loc(d, fc))
                }
                var canonical = clang_getCanonicalType(clang_getCursorType(fc))
                rec.fields |> push(ClangField(loc_key = inner_key, spelling = string(clang_getTypeSpelling(canonical)), bit_off = bit_off, record = inner))
            }
        } elif (fk == CXCursorKind.EnumDecl && clang_isCursorDefinition(fc) != 0u) {
            register_enum(d, fc)
        } elif (fk == CXCursorKind.FieldDecl) {
            register_dims(d, fc)
            var declared = clang_getCursorType(fc)
            // a program record holding an external one by value (`struct tm t;`) needs its layout
            register_external_type(d, declared)
            var canonical = clang_getCanonicalType(declared)
            let is_bf = clang_Cursor_isBitField(fc) != 0u
            // a `va_list` field is known by its declaration chain, which the msvc canonical
            // `char *` loses
            let va = type_holds_va(declared)
            let spelling = va == VA_EXACT ? VA_BUILTIN : string(clang_getTypeSpelling(canonical))
            if (va == VA_INSIDE) {
                fail(d, "`{string(clang_getTypeSpelling(declared))}`: a pointer to a `va_list` or an array of them is not lowered yet", cursor_loc(d, fc))
            }
            rec.fields |> push(ClangField(name = string(clang_getCursorSpelling(fc)), loc_key = cursor_key(d, fc), spelling = spelling, bit_off = clang_Cursor_getOffsetOfField(fc), bit_w = is_bf ? clang_getFieldDeclBitWidth(fc) : 0, is_bitfield = is_bf, record = named_definition(d, declared)))
        }
        return CXChildVisitResult.Continue
    }
    let idx = length(d.records)
    if (key_exists(d.record_by_spelling, rec.spelling)) {
        // a tag defined again in another scope, or an unnamed one clang spells by the location
        // two definitions share, a record nested in this one included: keyed apart until
        // `name_shared_tags` names it
        d.shared_tags |> insert(rec.spelling)
        rec.spelling = "{rec.spelling}#{idx}"
    }
    if (!tagged) {
        d.anon_spellings[raw] = rec.spelling
    }
    if (!rec.block_scope && !unnamed) {
        d.file_record_by_tag[rec.c_spelling] = idx
    }
    d.record_by_spelling[rec.spelling] = idx
    d.record_by_loc[key] = idx
    d.records |> emplace(rec)
}

// whether a record definition lies in a block: C scopes a record nested in another with the
// outer one, and libclang's semantic parent of either is then the unit
def private in_block_scope(var c : CXCursor) : bool => clang_getCursorKind(clang_getCursorSemanticParent(c)) != CXCursorKind.TranslationUnit

// whether a record definition lies in a function's parameter list: before the function's body
// in the unit's order, which tells a file the body includes from one ahead of it
def private in_prototype_scope(var c : CXCursor) : bool {
    var owner = clang_getCursorSemanticParent(c)
    if (clang_getCursorKind(owner) != CXCursorKind.FunctionDecl) {
        return false
    }
    var before_body = true
    clang_visitChildren(owner) $(var kid, _parent) {
        if (clang_getCursorKind(kid) == CXCursorKind.CompoundStmt) {
            before_body = clang_isBeforeInTranslationUnit(clang_getCursorLocation(c), clang_getCursorLocation(kid)) != 0u
        }
        return CXChildVisitResult.Continue
    }
    return before_body
}

// an enum whose tag a record of the unit has too (`struct E` at file scope, `enum E` in a block:
// one name space of tags, two das types) is keyed apart like a tag defined again, so
// `name_shared_tags` numbers it and the scopes name it
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#shared-tags")]
def private share_enum_tags(var d : Dumper) {
    var record_tags : table<string>
    for (rec in d.records) {
        record_tags |> insert(tag_of(rec.c_spelling))
    }
    for (eidx in range(length(d.enums))) {
        let spelling = d.enums[eidx].spelling
        if (find(spelling, "#") < 0 && key_exists(record_tags, tag_of(spelling))) {
            d.shared_tags |> insert(spelling)
            d.enums[eidx].spelling = "{spelling}#{eidx}"
            d.enum_by_spelling |> erase(spelling)
            d.enum_by_spelling[d.enums[eidx].spelling] = eidx
        }
    }
}

// each record whose tag another definition took first gets the first numbered tag no record,
// enum or typedef of the unit spells (`struct T` again in a block is `struct T1`)
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#shared-tags")]
def private name_shared_tags(var d : Dumper) {
    var taken : table<string>
    for (rec in d.records) {
        taken |> insert(tag_of(rec.c_spelling))
    }
    for (en in d.enums) {
        taken |> insert(tag_of(en.spelling))
    }
    for (name in keys(d.typedef_spellings)) {
        taken |> insert(name)
    }
    for (name in keys(d.unit_names)) {
        taken |> insert(name)
    }
    for (ridx in range(length(d.records))) {
        if (d.records[ridx].prototype_scope && key_exists(d.shared_tags, d.records[ridx].c_spelling)) {
            fail(d, "`{d.records[ridx].c_spelling}` defined in a parameter list, while the file defines it elsewhere too; not lowered yet", d.records[ridx].at)
            return
        }
        let temp = d.records[ridx].spelling
        if (find(temp, "#") < 0) {
            continue
        }
        let tag = tag_of(d.records[ridx].c_spelling)
        var n = 1
        while (key_exists(taken, "{tag}{n}")) {
            n++
        }
        taken |> insert("{tag}{n}")
        d.records[ridx].spelling = "{d.records[ridx].is_union ? "union" : "struct"} {tag}{n}"
        d.record_by_spelling |> erase(temp)
        d.record_by_spelling[d.records[ridx].spelling] = ridx
    }
    for (eidx in range(length(d.enums))) {
        let temp = d.enums[eidx].spelling
        if (find(temp, "#") < 0) {
            continue
        }
        let tag = tag_of(d.enums[eidx].c_spelling)
        var n = 1
        while (key_exists(taken, "{tag}{n}")) {
            n++
        }
        taken |> insert("{tag}{n}")
        d.enums[eidx].spelling = "enum {tag}{n}"
        d.enum_by_spelling |> erase(temp)
        d.enum_by_spelling[d.enums[eidx].spelling] = eidx
    }
}

// the tag of a `struct`, `union` or `enum` spelling
def private tag_of(spelling : string) : string {
    let space = find(spelling, " ")
    return space < 0 ? spelling : slice(spelling, space + 1)
}

// the bit offset of anonymous member record `inner` inside the record of type `ct`: clang
// answers by a name the member makes visible, less that name's offset inside the member; -1
// when it makes none visible
def private anonymous_offset(d : Dumper; var ct : CXType; inner : int) : int64 {
    var name_bit_off = 0l
    let name = visible_name(d, inner, 0, name_bit_off)
    if (empty(name)) {
        return -1l
    }
    let at = clang_Type_getOffsetOf(ct, name)
    return at < 0l ? -1l : at - name_bit_off
}

// a named field record `idx` makes visible, through its own anonymous members (at most
// `MAX_ANONYMOUS_DEPTH` deep), and its bit offset inside the record (into `bit_off`); "" when
// there is none
def private visible_name(d : Dumper; idx, depth : int; var bit_off : int64&) : string {
    if (depth > MAX_ANONYMOUS_DEPTH) {
        return ""
    }
    for (f in d.records[idx].fields) {
        if (!empty(f.name)) {
            bit_off = f.bit_off
            return f.name
        }
        let inner = f.is_bitfield ? -1 : d.record_by_loc?[f.loc_key] ?? -1
        if (inner >= 0 && inner != idx && f.bit_off >= 0l) {
            var name_bit_off = 0l
            let name = visible_name(d, inner, depth + 1, name_bit_off)
            if (!empty(name)) {
                bit_off = f.bit_off + name_bit_off
                return name
            }
        }
    }
    return ""
}

// how deep `visible_name` follows anonymous members inside anonymous members
let private MAX_ANONYMOUS_DEPTH = 64

// a file name as the dump or libclang spells it, made canonical (symbolic links and `..`
// resolved); "" for a buffer that is no file (`<scratch space>`, `<built-in>`)
def private canonical_file(var d : Dumper; name : string) : string {
    if (empty(name) || name |> starts_with("<")) {
        return ""
    }
    var full = d.canonical_files?[name] ?? ""
    if (empty(full)) {
        full = get_full_file_name(name)
        d.canonical_files[name] = full
    }
    return full
}

// whether a declaration in file `name` belongs to the program: a file under the program root
// outside the own libc headers' folder; every other file (a libc header's) is external
[arch(at="ARCHITECTURE_DUMPER.md#file-policy")]
def private in_program(var d : Dumper; name : string) : bool {
    let full = canonical_file(d, name)
    return full |> starts_with(d.program_dir) && !(full |> starts_with(d.own_headers_dir))
}

// the file of a libclang location, as `clang_getExpansionLocation` and its siblings give it, by
// the name `names` reads it by
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#file-macro")]
def private file_name(names : ClangNames; var file : CXFile) : string => file == null ? "" : clang_name(names, string(clang_getFileName(file)))

// a cursor's location as the dump reports it: the expansion file, line and column, a re-dump's as
// the source has it (`source_place`)
def private cursor_loc(d : Dumper; var c : CXCursor) : CirLoc {
    var file : CXFile
    var line, column, offset : uint
    clang_getExpansionLocation(clang_getCursorLocation(c), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
    let place = CirLoc(file = file_name(d.clang_names, file), line = int(line), col = int(column))
    return empty(d.entry_spans) ? place : source_place(d, place)
}

// the key that joins a libclang cursor to the JSON dump's node for it: the canonical file and
// byte offset of the expansion site and of the spelling (the two differ for a macro-produced
// token, and are the token's own otherwise); the offset, unlike the line, is on every JSON
// location, and `complete_locs` gives each its file
[arch(at="ARCHITECTURE_DUMPER.md#file-policy")]
def private cursor_key(var d : Dumper; var c : CXCursor) : string {
    var file, spelled_file : CXFile
    var line, column, offset, spelled : uint
    var loc = clang_getCursorLocation(c)
    clang_getExpansionLocation(loc, safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
    clang_getSpellingLocation(loc, safe_addr(spelled_file), safe_addr(line), safe_addr(column), safe_addr(spelled))
    return "{canonical_file(d, file_name(d.clang_names, file))}:{int(offset)}:{canonical_file(d, file_name(d.clang_names, spelled_file))}:{int(spelled)}"
}

def private node_key(var d : Dumper; js : JsonValue?) : string {
    let given = has_loc(js) ? js?["loc"] : js?["range"]?["begin"]
    let at = is_present(given?["expansionLoc"]) ? given?["expansionLoc"] : given
    let spelled = is_present(given?["spellingLoc"]) ? given?["spellingLoc"] : given
    return "{canonical_file(d, at?["file"] ?? "")}:{int(at?["offset"] ?? -1l)}:{canonical_file(d, spelled?["file"] ?? "")}:{int(spelled?["offset"] ?? -1l)}"
}

// the key of a node's first token, as `extent_key` gives a cursor's
def private begin_key(var d : Dumper; js : JsonValue?) : string {
    let given = js?["range"]?["begin"]
    let at = is_present(given?["expansionLoc"]) ? given?["expansionLoc"] : given
    let spelled = is_present(given?["spellingLoc"]) ? given?["spellingLoc"] : given
    return "{canonical_file(d, at?["file"] ?? "")}:{int(at?["offset"] ?? -1l)}:{canonical_file(d, spelled?["file"] ?? "")}:{int(spelled?["offset"] ?? -1l)}"
}

// the key of a cursor's first token, in `cursor_key`'s form
def private extent_key(var d : Dumper; var c : CXCursor) : string {
    var file, spelled_file : CXFile
    var line, column, offset, spelled : uint
    var loc = clang_getRangeStart(clang_getCursorExtent(c))
    clang_getExpansionLocation(loc, safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
    clang_getSpellingLocation(loc, safe_addr(spelled_file), safe_addr(line), safe_addr(column), safe_addr(spelled))
    return "{canonical_file(d, file_name(d.clang_names, file))}:{int(offset)}:{canonical_file(d, file_name(d.clang_names, spelled_file))}:{int(spelled)}"
}

// the key of cursor `c` in family `s`'s table: its location key and the index of its visit
// among the cursors there, a repeat visit given its first visit's
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#instance-keys")]
def private instance_key(var d : Dumper; var s : InstanceSet; var c : CXCursor) : string {
    let key = cursor_key(d, c)
    var visit = -1
    var seen = 0
    if (key_exists(s.cursors, key)) {
        for (other in s.cursors[key]) {
            var met = other
            if (visit < 0 && clang_equalCursors(met, c) != 0u) {
                visit = seen
            }
            seen++
        }
    }
    if (visit < 0) {
        visit = seen
        s.cursors[key] |> push(c)
        s.places[key] |> push(d.object_list > 0 ? "{d.object_list}:{d.object_path}/{padded(int64(d.object_item))}" : "")
    }
    return "{key}#{visit}"
}

// each key's visit indices in translation-unit order, while the unit lives: two inclusions of one
// file, and two cursors one macro expansion spells from one argument, are told apart by
// `clang_isBeforeInTranslationUnit`; cursors it cannot order keep their visit order. Two cursors
// of one initializer list holding a designation go in the order of their places in the object,
// the dump's order (`walk_designated_list`); a cursor in an item a later item overrides, which the
// dump does not hold, takes no instance
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#instance-keys")]
def private order_instances(var s : InstanceSet; list_items : table<int; array<PlacedItem>>) {
    for (key, cursors in keys(s.cursors), values(s.cursors)) {
        var order : array<int>
        order |> reserve(length(cursors))
        var inscope places <- [for (place in s.places[key]); surviving_place(place, list_items)]
        for (visit in range(length(cursors))) {
            if (places[visit] == OVERRIDDEN) {
                continue
            }
            var at = length(order)
            while (at > 0) {
                if (!placed_before(places[visit], places[order[at - 1]], cursors[visit], cursors[order[at - 1]])) {
                    break
                }
                at--
            }
            order |> push(visit, at)
        }
        s.order[key] <- order
    }
}

// whether cursor `later`, at place `later_place`, goes before cursor `earlier`: by their places
// where both lie in one list holding a designation, else by the translation unit
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#designated-places")]
def private placed_before(later_place, earlier_place : string; var later, earlier : CXCursor) : bool {
    let list_end = find(later_place, ":")
    if (list_end > 0 && slice(later_place, 0, list_end + 1) == slice(earlier_place, 0, list_end + 1)) {
        return later_place < earlier_place
    }
    return clang_isBeforeInTranslationUnit(clang_getCursorLocation(later), clang_getCursorLocation(earlier)) != 0u
}

// the place of a cursor no item holds where a later item of its list overrides it
let OVERRIDDEN = "-"

// the place a cursor at place `place` (`instance_key`) keeps in the dump: `OVERRIDDEN` where a
// later item of its list initializes the item's subobject or one enclosing it (C99 6.7.8p19),
// the dump holding the later one only; in ranges, or in ranges' braced lists, the first place they
// span that no later item overrides, where the dump's tree meets the shared node first
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#designated-places")]
def private surviving_place(place : string; list_items : table<int; array<PlacedItem>>) : string {
    let list_end = find(place, ":")
    let item_at = find(place, "/")
    if (list_end <= 0 || item_at < 0) {
        return place
    }
    let item = to_int(slice(place, item_at + 1))
    var kept = OVERRIDDEN
    get(list_items, to_int(slice(place, 0, list_end))) $(items) {
        let own = items[item]
        if (find(own.path, "?") >= 0) {
            kept = place
            return
        }
        // the ranges whose one node holds the item, outer first: its own and those of the braced
        // lists it lies in; their places go in the object's order, the outer range's position first
        var inscope spans : array<PlacedItem>
        var k = item
        while (k >= 0) {
            if (items[k].range_level >= 0) {
                spans |> push(items[k])
            }
            k = items[k].parent
        }
        sort(spans) <| cmp_by(_.range_level)
        var inscope parts <- place_parts(own.path)
        if (first_free(parts, spans, 0, items, item + 1)) {
            kept = "{slice(place, 0, list_end + 1)}{joined_place(parts)}{slice(place, item_at)}"
        }
    }
    return kept
}

// the place positions `parts` spell (`padded`)
def private joined_place(parts : array<int64>) : string {
    return build_string() $(var writer) {
        for (part in parts) {
            writer |> write(padded(part))
            writer |> write(".")
        }
    }
}

// the first place in the object's order, from `parts` on, that ranges `spans[at:]` span (each
// over its own level) and no item of `items` from `later` on covers, into `parts`; false where
// every one is covered. A range's positions are tried only at its first and one past the end of
// what a later item covers at its level, where whether a later item covers the place can
// change, so the cost follows the items as written, never the range's length
def private first_free(var parts : array<int64>; spans : array<PlacedItem>; at : int; items : array<PlacedItem>; later : int) : bool {
    if (at == length(spans)) {
        let path = joined_place(parts)
        for (k in range(later, length(items))) {
            if (covers(items[k], path)) {
                return false
            }
        }
        return true
    }
    let level = spans[at].range_level
    let first = place_parts(spans[at].path)[level]
    var inscope tries : array<int64>
    tries |> push(first)
    for (k in range(later, length(items))) {
        var inscope over <- place_parts(items[k].path)
        if (find(items[k].path, "?") < 0 && level < length(over)) {
            let next = (items[k].range_level == level ? items[k].range_last : over[level]) + 1l
            if (next > first && next <= spans[at].range_last) {
                tries |> push(next)
            }
        }
    }
    sort(tries)
    for (v in tries) {
        parts[level] = v
        if (first_free(parts, spans, at + 1, items, later)) {
            return true
        }
    }
    return false
}

// the instance ordinal of each node of the dump's tree under `js` in `typedef_instances`,
// `enum_ref_instances`, `trait_instances` or `offsetof_instances`, by node id, in tree order at its key; each node is numbered once
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#instance-keys")]
def private number_instances(var d : Dumper; js : JsonValue?) {
    let kind = node_kind(js)
    if (kind == "TypedefDecl") {
        number_instance(d, d.typedef_instances, js)
    } elif (kind == "DeclRefExpr" && (js?["referencedDecl"]?["kind"] ?? "") == "EnumConstantDecl") {
        number_instance(d, d.enum_ref_instances, js)
    } elif (kind == "UnaryExprOrTypeTraitExpr" || kind == "TypeTraitExpr" || (kind == "CallExpr" && child_count(js) > 0 && callee_is_builtin((js?["inner"] as _array)[0], CLASSIFY_TYPE))) {
        number_instance(d, d.trait_instances, js)
    } elif (kind == "OffsetOfExpr") {
        number_instance(d, d.offsetof_instances, js)
    } elif (kind == "CallExpr" && child_count(js) > 0 && callee_is_builtin((js?["inner"] as _array)[0], CONSTANT_P)) {
        number_instance(d, d.constant_p_instances, js)
    } elif (kind == "CallExpr" && !empty(fp_builtin_callee(js))) {
        number_instance(d, d.fp_call_instances, js)
    } elif (kind == "EnumDecl" && child_count(js) > 0) {
        number_instance(d, d.enum_instances, js)
    } elif (kind == "RecordDecl" && (js?["completeDefinition"] ?? false)) {
        number_instance(d, d.record_instances, js)
    }
    for (key in fixed_array("array_filler", "inner")) {
        let kids = js?[key]
        if (kids is _array) {
            for (kid in kids as _array) {
                number_instances(d, kid)
            }
        }
    }
}

def private number_instance(var d : Dumper; var s : InstanceSet; js : JsonValue?) {
    let id = js?["id"] ?? ""
    if (!key_exists(s.node_ordinals, id)) {
        let key = node_key(d, js)
        let ordinal = s.node_counts?[key] ?? 0
        s.node_counts[key] = ordinal + 1
        s.node_ordinals[id] = ordinal
    }
}

// the key `instance_key` gave the libclang cursor of node `js`, one of family `s`'s `what`s: the
// cursor of the node's ordinal at its key. Where libclang meets an instance there, both walks
// must count the key's instances alike, or the pairing fails closed at `at`; a key libclang never
// meets pairs nothing
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#instance-keys")]
def private node_instance_key(var d : Dumper; var s : InstanceSet; what : string; js : JsonValue?; at : CirLoc) : string {
    let key = node_key(d, js)
    if (!key_exists(s.order, key)) {
        return ""
    }
    let seen = length(s.order[key])
    let counted = s.node_counts?[key] ?? 0
    let ordinal = s.node_ordinals?[js?["id"] ?? ""] ?? -1
    var unplaced = false
    for (place in s.places[key]) {
        unplaced = unplaced || (!empty(place) && key_exists(d.unplaced_lists, to_int(slice(place, 0, find(place, ":")))))
    }
    if (unplaced && length(s.cursors[key]) > 1) {
        // queue row 138: an item of the list has no place its designators give
        fail(d, "{what}s one macro expansion spells in an initializer list holding a designation with an item whose place in the object is not computed (an excess item, an item inside an earlier expression of aggregate type, a range over rows its spelling does not decide) are not lowered", at)
        return ""
    }
    if (seen != counted || ordinal < 0 || ordinal >= seen) {
        fail(d, "libclang sees {seen} {what}s at this location and the dump {counted}, this one numbered {ordinal}: no instance pairs them", at)
        return ""
    }
    return "{key}#{s.order[key][ordinal]}"
}

// every program expression whose type names a tag defined more than once, noted for
// `scoped_record`, once every definition is registered; an expression's key is its function's
// name and its first token's, since a file included in two functions spells two at one token
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#shared-tags")]
def private note_shared_exprs(var d : Dumper; var root : CXCursor) {
    clang_visitChildren(root) $(var top, _parent) {
        let fn = clang_getCursorKind(top) == CXCursorKind.FunctionDecl ? string(clang_getCursorSpelling(top)) : ""
        note_shared_exprs_in(d, top, fn)
        return CXChildVisitResult.Continue
    }
}

[arch(at="ARCHITECTURE_DUMPER_TAGS.md#shared-tags")]
def private note_shared_exprs_in(var d : Dumper; var c : CXCursor; fn : string) {
    clang_visitChildren(c) $(var kid, _parent) {
        if (!in_program(d, cursor_loc(d, kid).file)) {
            return CXChildVisitResult.Continue
        }
        let key = extent_key(d, kid)
        let typ = clang_getCursorType(kid)
        if (clang_getCursorKind(kid) == CXCursorKind.UnaryExpr) {
            note_operand_records(d, kid, key)
        }
        if (clang_isExpression(clang_getCursorKind(kid)) != 0u) {
            note_type_record(d, typ, "{fn}|{key}", d.expr_records)
        } elif (clang_getCursorKind(kid) == CXCursorKind.VarDecl && in_block_scope(kid)) {
            note_type_record(d, typ, key, d.decl_records)
        }
        return CXChildVisitResult.Recurse
    }
}

// the records of tags defined more than once that the type operand of `sizeof` or `_Alignof`
// cursor `c` names, noted under `key`: libclang shows the operand as the references and the
// definitions of its tags and typedefs, below which the operand's own expressions (an array
// bound) are operators of their own
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#shared-tags")]
def private note_operand_records(var d : Dumper; var c : CXCursor; key : string) {
    clang_visitChildren(c) $(var kid, _parent) {
        let kind = clang_getCursorKind(kid)
        if (clang_isExpression(kind) != 0u) {
            return CXChildVisitResult.Continue
        }
        if (kind == CXCursorKind.TypeRef || kind == CXCursorKind.StructDecl || kind == CXCursorKind.UnionDecl || kind == CXCursorKind.EnumDecl) {
            note_type_record(d, clang_getCursorType(kid), key, d.operand_records)
            return CXChildVisitResult.Continue
        }
        return CXChildVisitResult.Recurse
    }
}

// every expression of a program declaration whose type spells a typedef name two declarations
// give two types or a `typeof`, noted with libclang's canonical spelling for `node_type` by its
// site and its ordinal among the site's expressions in tree order, which the dump's walk numbers
// alike (`number_typed_exprs`): a file included twice, or a macro, spells expressions at one first
// token that clang types apart. The expressions of a type a declaration, a cast, a compound
// literal or a `sizeof` spells, which the JSON leaves out, are left unnumbered (`in_type_operand`)
def private note_typed_exprs(var d : Dumper; var c : CXCursor) {
    clang_visitChildren(c) $(var kid, _parent) {
        if (in_program(d, cursor_loc(d, kid).file)) {
            walk_typed_exprs(d, kid, "/{cursor_key(d, kid)}")
        }
        return CXChildVisitResult.Continue
    }
}

// `chain` is the keys of every declaration and statement enclosing `c`'s children
def private walk_typed_exprs(var d : Dumper; var c : CXCursor; chain : string) {
    clang_visitChildren(c) $(var kid, _parent) {
        if (in_type_operand(d, c, kid)) {
            return CXChildVisitResult.Continue
        }
        let kind = clang_getCursorKind(kid)
        // an initializer list is read as its object's type (`node_type`), never by its site
        if (clang_isExpression(kind) != 0u && kind != CXCursorKind.InitListExpr) {
            var t = clang_getCursorType(kid)
            let spelled = string(clang_getTypeSpelling(t))
            var tagged : table<string; table<string; int>>
            note_type_record(d, t, "", tagged)
            if (typed_by_node(d, spelled) || !empty(tagged)) {
                let site = "{chain}|{extent_key(d, kid)}|{spelled}"
                let ordinal = d.expr_counts?[site] ?? 0
                d.expr_counts[site] = ordinal + 1
                d.expr_typedefs["{site}#{ordinal}"] = string(clang_getTypeSpelling(clang_getCanonicalType(t)))
                if (!empty(tagged)) {
                    note_type_record(d, t, "{site}#{ordinal}", d.expr_site_records)
                }
            }
        }
        // a declaration's key is its name's: libclang's extent of `struct { ... } s` begins at `s`
        let inner = clang_isDeclaration(kind) != 0u ? "{chain}/{cursor_key(d, kid)}" : clang_isStatement(kind) != 0u ? "{chain}/{extent_key(d, kid)}" : chain
        walk_typed_exprs(d, kid, inner)
        return CXChildVisitResult.Continue
    }
}

// whether an expression's type spelling `spelled` is read from libclang's type of the node: one
// naming a shared typedef, or spelling a `typeof`
def private typed_by_node(d : Dumper; spelled : string) : bool => names_shared_typedef(d, spelled) || find(spelled, TYPEOF) >= 0

// whether JSON type `type_js` spells a tag defined more than once, by its own spelling or the
// one it desugars to: the expressions `walk_typed_exprs` numbers by the record libclang gives
// their type. A longer tag a shared one begins (`enum EN` of `enum E`) numbers a site no shared
// tag's reading consults
def private names_shared_tag(d : Dumper; type_js : JsonValue?) : bool {
    var found = false
    for (spelled in fixed_array(type_js?["qualType"] ?? "", type_js?["desugaredQualType"] ?? "")) {
        for (tag in keys(d.shared_tags)) {
            found = found || find(spelled, tag) >= 0
        }
    }
    return found
}

// the site and ordinal of each expression under JSON node `js` whose type `typed_by_node` reads,
// as `note_typed_exprs` counts them, `chain` the keys of the declarations and statements
// enclosing `js`. Each node is numbered once: clang's semantic form of `[0 ... 1] = e` holds
// one node `e` twice
def private number_typed_exprs(var d : Dumper; js : JsonValue?; chain : string) {
    let named = js?["type"]?["qualType"] ?? ""
    let id = js?["id"] ?? ""
    let typed = is_present(js?["valueCategory"])
    let kind = node_kind(js)
    // an initializer list is not numbered, as libclang's walk numbers none: clang's semantic form
    // holds a list for each record or array whose braces the source leaves out
    if (typed && kind != "InitListExpr" && (typed_by_node(d, named) || names_shared_tag(d, js?["type"])) && !key_exists(d.expr_sites, id)) {
        let site = "{chain}|{begin_key(d, js)}|{named}"
        let ordinal = d.expr_dump_counts?[site] ?? 0
        d.expr_dump_counts[site] = ordinal + 1
        d.expr_sites[id] = (site = site, ordinal = ordinal)
    }
    let inner_chain = typed ? chain : kind |> ends_with("Decl") ? "{chain}/{node_key(d, js)}" : kind |> ends_with("Stmt") ? "{chain}/{begin_key(d, js)}" : chain
    // an array's initializer list with a filler lists its elements under `array_filler`
    for (key in fixed_array("array_filler", "inner")) {
        let kids = js?[key]
        if (kids is _array) {
            for (kid in kids as _array) {
                if (kind != "InitListExpr" || !is_list_conversion(kid)) {
                    number_typed_exprs(d, kid, inner_chain)
                    continue
                }
                // the semantic form's conversion of a list item to its own type, which the
                // source's form libclang walks does not hold, is its operand's site
                let operand = (kid?["inner"] as _array)[0]
                number_typed_exprs(d, operand, inner_chain)
                let at_operand = d.expr_sites?[operand?["id"] ?? ""] ?? (site = "", ordinal = -1)
                if (at_operand.ordinal >= 0) {
                    d.expr_sites[kid?["id"] ?? ""] = at_operand
                }
            }
        }
    }
}

// whether initializer list item `js` is an implicit conversion of its one record operand to the
// operand's own type (`LValueToRValue` of a record), which the source's form does not hold; a
// scalar item's conversion (`[1] = ev` of an enum `ev`) is in both forms
def private is_list_conversion(js : JsonValue?) : bool {
    if (node_kind(js) != "ImplicitCastExpr" || child_count(js) != 1) {
        return false
    }
    let given = js?["type"]
    let record = given?["desugaredQualType"] ?? given?["qualType"] ?? ""
    return (record |> starts_with("struct ") || record |> starts_with("union ")) && ((js?["inner"] as _array)[0]?["type"]?["qualType"] ?? "") == (given?["qualType"] ?? "")
}

// libclang's canonical spelling of the expression at ordinal `ordinal` of site `at`: the one
// every expression of the site has, else the ordinal's where both walks count the site alike;
// "" where neither holds or libclang numbers no expression there
def private typed_canonical(d : Dumper; at : string; ordinal : int) : string {
    let count = d.expr_counts?[at] ?? 0
    if (count == 0) {
        return ""
    }
    let first = d.expr_typedefs?["{at}#0"] ?? ""
    var agreed = true
    for (idx in range(1, count)) {
        agreed = agreed && (d.expr_typedefs?["{at}#{idx}"] ?? "") == first
    }
    if (agreed) {
        return first
    }
    return count == (d.expr_dump_counts?[at] ?? 0) ? (d.expr_typedefs?["{at}#{ordinal}"] ?? "") : ""
}

// the canonical type `typ` names through pointers and arrays
def private pointed_type(typ : CXType) : CXType {
    var given = typ
    var t = clang_getCanonicalType(given)
    while (t.kind == CXTypeKind.Pointer || t.kind == CXTypeKind.ConstantArray || t.kind == CXTypeKind.IncompleteArray) {
        t = clang_getCanonicalType(t.kind == CXTypeKind.Pointer ? clang_getPointeeType(t) : clang_getArrayElementType(t))
    }
    return t
}

// the index of the record or enum definition canonical type `t` names, -1 for another type or
// one libclang registered no definition of
def private definition_of(var d : Dumper; t : CXType) : int {
    if (t.kind != CXTypeKind.Record && t.kind != CXTypeKind.Enum) {
        return -1
    }
    var given = t
    var definition = clang_getCursorDefinition(clang_getTypeDeclaration(given))
    if (clang_Cursor_isNull(definition) != 0) {
        return -1
    }
    return t.kind == CXTypeKind.Enum ? (d.enum_by_loc?[instance_key(d, d.enum_instances, definition)] ?? -1) : (d.record_by_loc?[instance_key(d, d.record_instances, definition)] ?? -1)
}

// the record definition type `typ` names through pointers and arrays, -1 for none
def private named_definition(var d : Dumper; typ : CXType) : int {
    let t = pointed_type(typ)
    return t.kind == CXTypeKind.Record ? definition_of(d, t) : -1
}

// the record of a tag defined more than once that type `typ` names, through pointers and arrays,
// noted in `notes` under `key` (an expression's or a declaration's first token) for
// `scoped_record`, -1 where two notes of one tag there disagree
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#shared-tags")]
def private note_type_record(var d : Dumper; typ : CXType; key : string; var notes : table<string; table<string; int>>) {
    var t = pointed_type(typ)
    if (t.kind == CXTypeKind.FunctionProto || t.kind == CXTypeKind.FunctionNoProto) {
        // a function type names its result's and its parameters' tags (`int (*)(enum E)`)
        note_type_record(d, clang_getResultType(t), key, notes)
        for (i in range(max(clang_getNumArgTypes(t), 0))) {
            note_type_record(d, clang_getArgType(t, uint(i)), key, notes)
        }
        return
    }
    let ridx = definition_of(d, t)
    if (ridx < 0) {
        return
    }
    let is_enum = t.kind == CXTypeKind.Enum
    let tag = is_enum ? d.enums[ridx].c_spelling : d.records[ridx].c_spelling
    if (!key_exists(d.shared_tags, tag)) {
        return
    }
    let known = key_exists(notes, key) && key_exists(notes[key], tag) ? notes[key][tag] : ridx
    notes[key][tag] = known == ridx ? ridx : -1
}

// an enum definition with clang's evaluated values; a typedef-named anonymous enum takes its
// tag back the way a record does
def private register_enum(var d : Dumper; var c : CXCursor) {
    // a block-scoped enum is visited under its statement and again under the variable's type;
    // two inclusions of one file, or one macro expansion, define two at one location
    let instance = instance_key(d, d.enum_instances, c)
    if (key_exists(d.enum_by_loc, instance)) {
        return
    }
    var underlying = clang_getEnumDeclIntegerType(c)
    var en = ClangEnum(spelling = own_spelling(d, c, "enum"), underlying_w = clang_Type_getSizeOf(underlying) * 8l, underlying_signed = !(string(clang_getTypeSpelling(underlying)) |> starts_with("unsigned ")))
    clang_visitChildren(c) $(var ic, _ip) {
        if (clang_getCursorKind(ic) == CXCursorKind.EnumConstantDecl) {
            // the value as C reads it: past INT_MAX for an unsigned underlying type
            let v = en.underlying_signed ? clang_getEnumConstantDeclValue(ic) : int64(clang_getEnumConstantDeclUnsignedValue(ic))
            en.items |> push(CirEnumItem(name = string(clang_getCursorSpelling(ic)), v = v))
        }
        return CXChildVisitResult.Continue
    }
    let idx = length(d.enums)
    en.c_spelling = en.spelling
    if (key_exists(d.enum_by_spelling, en.spelling)) {
        // a tag defined again in another scope, or an unnamed one clang spells by the location
        // two definitions share: keyed apart until `name_shared_tags` names it
        d.shared_tags |> insert(en.spelling)
        en.spelling = "{en.spelling}#{idx}"
    }
    if (!in_block_scope(c) && !is_unnamed_tag(tag_of(en.spelling))) {
        d.file_record_by_tag[en.c_spelling] = idx
    }
    d.enum_by_spelling[en.spelling] = idx
    d.enum_by_loc[instance] = idx
    d.enum_ats[instance] = cursor_loc(d, c)
    d.enums |> emplace(en)
}

// the dump's spelling of a tagged type: libclang spells a typedef-named anonymous one by the
// typedef name alone, where the dump keeps the tag
def private own_spelling(var d : Dumper; var c : CXCursor; tag : string) : string {
    let raw = unscoped_spelling(string(clang_getTypeSpelling(clang_getCursorType(c))))
    if (raw |> starts_with(tag + " ")) {
        return raw
    }
    d.anon_spellings[raw] = tag + " " + raw
    return tag + " " + raw
}

// the enum constant a `DeclRefExpr` names, with its enum's spelling; empty for any other cursor
def private enum_constant_of(var d : Dumper; var c : CXCursor) : ClangEnumRef {
    var ref = clang_getCursorReferenced(c)
    if (clang_getCursorKind(ref) != CXCursorKind.EnumConstantDecl) {
        return ClangEnumRef()
    }
    var owner = clang_getCursorSemanticParent(ref)
    return ClangEnumRef(item = string(clang_getCursorSpelling(ref)), enum_spelling = unscoped_spelling(string(clang_getTypeSpelling(clang_getCursorType(owner)))), enum_key = instance_key(d, d.enum_instances, owner))
}

// the enum type of the enum constant `ref` names: its own definition's, a block's that defines
// the tag again included
def private ref_enum_type(var d : Dumper; ref : ClangEnumRef; at : CirLoc) : int {
    let eidx = d.enum_by_loc?[ref.enum_key] ?? -1
    return enum_type(d, eidx >= 0 ? d.enums[eidx].spelling : tagged_spelling(d, ref.enum_spelling), at)
}

// the dimensions of an array declarator, outermost first: libclang lists the size expressions
// as children innermost first, and a variable's initializer after them
def private register_dims(var d : Dumper; var c : CXCursor) {
    var init = clang_getCursorKind(c) == CXCursorKind.VarDecl ? clang_Cursor_getVarDeclInitializer(c) : clang_getNullCursor()
    var dims : array<ClangEnumRef>
    var named = false
    clang_visitChildren(c) $(var kid, _kp) {
        let kk = clang_getCursorKind(kid)
        if (clang_isExpression(kk) == 0u || clang_equalCursors(kid, init) != 0u) {
            return CXChildVisitResult.Continue
        }
        let ref = enum_constant_of(d, kid)
        dims |> push(ref)
        named = named || is_constant(ref)
        return CXChildVisitResult.Continue
    }
    if (named) {
        dims |> reverse()
        d.enum_dims_by_loc[cursor_key(d, c)] <- dims
    }
}

// an `offsetof(T, f)`, which libclang shows as an unexposed expression whose children are the
// type's reference, then one member reference per designator member (an index an expression); a
// designated initializer has member references but no type reference
def private register_offsetof(var d : Dumper; var c : CXCursor) {
    var off : ClangOffsetof
    var members = 0
    var others = 0
    clang_visitChildren(c) $(var kid, _kp) {
        let kind = clang_getCursorKind(kid)
        if (kind == CXCursorKind.TypeRef && empty(off.type_text)) {
            off.type_text = string(clang_getCursorSpelling(kid))
        } elif (kind == CXCursorKind.MemberRef) {
            off.member = string(clang_getCursorSpelling(kid))
            members++
        } else {
            others++
        }
        return CXChildVisitResult.Continue
    }
    // a designation's index or a type operand's expression: the dump holds no node of it
    if (members == 0 || empty(off.type_text) || d.unwritten_exprs > 0) {
        return
    }
    off.path = members > 1 || others > 0
    off.valued = off.path && evaluated_int(c, off.value)
    let key = cursor_key(d, c)
    if (!key_exists(d.offsetofs_by_loc, key)) {
        d.offsetofs_by_loc[key] <- array<ClangOffsetof>()
    }
    d.offsetofs_by_loc[key] |> push(off)
    d.offsetof_by_instance[instance_key(d, d.offsetof_instances, c)] = off
}

// an asm statement, as clang parsed it (the template a macro argument gives included): a compiler
// barrier, an empty template with no operand and no `goto` and at most clobbers, is "", since it
// orders nothing a das run observes; any other is the reason the conversion refuses it, an asm one
// macro expansion spells twice from one token keeping the first refusal
[arch(at="ARCHITECTURE_DUMPER.md#attributes-and-asm")]
def private register_asm(var d : Dumper; var c : CXCursor) {
    var reason = ""
    if (clang_Cursor_isGCCAssemblyHasGoto(c) != 0u) {
        reason = "`asm goto` jumps to a label from machine code; no emulation exists in the das runtime"
    } elif (!empty(string(clang_Cursor_getGCCAssemblyTemplate(c)))) {
        reason = "inline asm with template text is machine code; no emulation exists in the das runtime"
    } elif (clang_Cursor_getGCCAssemblyNumOutputs(c) != 0u || clang_Cursor_getGCCAssemblyNumInputs(c) != 0u) {
        reason = "inline asm with operands is a register binding; no emulation exists in the das runtime"
    }
    let key = cursor_key(d, c)
    let earlier = d.asm_by_loc?[key] ?? ""
    d.asm_by_loc[key] = empty(earlier) ? reason : earlier
}

// the section a declaration's `section` attribute or msvc's `__declspec(allocate(...))` names, as
// clang prints the declaration: the macros expanded and the string literals joined, which the
// JSON dump's `SectionAttr` omits
[arch(at="ARCHITECTURE_DUMPER.md#attributes-and-asm")]
def private register_section(var d : Dumper; var c : CXCursor) {
    return if (clang_Cursor_hasAttrs(c) == 0u)
    var policy = clang_getCursorPrintingPolicy(c)
    clang_PrintingPolicy_setProperty(policy, CXPrintingPolicyProperty.TerseOutput, 1u)
    let printed = string(clang_getCursorPrettyPrinted(c, policy))
    clang_PrintingPolicy_dispose(policy)
    var open = find(printed, "section(\"")
    var past = open + 9
    if (open < 0) {
        open = find(printed, "allocate(\"")
        past = open + 10
    }
    return if (open < 0)
    let close = find(printed, "\")", open)
    d.section_by_decl[cursor_key(d, c)] = slice(printed, past, close < 0 ? length(printed) : close)
}

//! Whether section `name` is one the C runtime of the target (`msvc` or linux) calls through at
//! startup or exit: linux's `.init_array`, `.fini_array`, `.preinit_array`, `.ctors`, `.dtors`,
//! `.init`, `.fini`, each alone or with a `.` suffix, msvc's `.CRT$X` ones. `name` is the section's
//! own text, its literal's escapes decoded.
[arch(at="ARCHITECTURE_DUMPER.md#attributes-and-asm")]
def startup_section_name(name : string; msvc : bool) : bool {
    return starts_with(name, ".CRT$X") if (msvc)
    for (run in [".init_array", ".fini_array", ".preinit_array", ".ctors", ".dtors", ".init", ".fini"]) {
        return true if (name == run || starts_with(name, "{run}."))
    }
    return false
}

let CONSTANT_P = "__builtin_constant_p"

// a `__builtin_constant_p` whose argument holds another one clang's evaluator cannot fold: the
// -O0 build answers by what its code generator folds, which no evaluation reproduces
let CONSTANT_P_NESTED = -1

// two calls at one key (one macro expansion spelling both from one token) clang answers apart,
// each then answered by its instance
let CONSTANT_P_SPLIT = -2

// a call the libclang pass never met
let CONSTANT_P_UNSEEN = -3

// a `__builtin_constant_p` the evaluator cannot fold whose argument holds a comma operator: the
// code generator emits the right operand on its own, which can be a constant
let CONSTANT_P_COMMA = -4

// clang's answer to a `__builtin_constant_p` call, as the pinned clang's -O0 build gives it: the
// evaluator's fold of the call (`clang_Cursor_Evaluate`); where it gives none the build answers
// `llvm.is_constant` over the value its code generator emits for the argument, which is 0 but
// across a comma operator, whose right operand the generator emits on its own, or a nested call:
// those two are refused (`probes/test_toolchain.das`)
[arch(at="ARCHITECTURE_DUMPER.md#builtin-constant-p")]
def private register_constant_p(var d : Dumper; var c : CXCursor) {
    if (!calls_builtin(c, CONSTANT_P)) {
        return
    }
    var v = 0
    var res = clang_Cursor_Evaluate(c)
    if (res != null) {
        v = clang_EvalResult_getKind(res) == CXEvalResultKind.Int && clang_EvalResult_getAsLongLong(res) != 0l ? 1 : 0
        clang_EvalResult_dispose(res)
    } elif (holds_constant_p(c)) {
        v = CONSTANT_P_NESTED
    } elif (holds_comma(c)) {
        v = CONSTANT_P_COMMA
    }
    let key = cursor_key(d, c)
    let earlier = d.constant_p_by_loc?[key] ?? v
    d.constant_p_by_loc[key] = earlier == v ? v : CONSTANT_P_SPLIT
    // a designation's index or a type operand's expression: the dump holds no node of it
    if (d.unwritten_exprs == 0) {
        d.constant_p_by_instance[instance_key(d, d.constant_p_instances, c)] = v
    }
}

// clang's spelling of a GNU `typeof`, `__typeof__` included
let TYPEOF = "typeof"

// the `typeof (...)` types under type `t`, each with the canonical spelling of the type it names:
// the dump spells a `typeof` by its operand and desugars only a whole spelling, so one inside a
// pointer, an array or a function type (`typeof (x) *`) resolves by this spelling
def private register_typeof(var d : Dumper; var t : CXType) {
    if (find(string(clang_getTypeSpelling(t)), TYPEOF) < 0) {
        return
    }
    if (t.kind == CXTypeKind.Pointer) {
        register_typeof(d, clang_getPointeeType(t))
    } elif (t.kind == CXTypeKind.ConstantArray || t.kind == CXTypeKind.IncompleteArray) {
        register_typeof(d, clang_getArrayElementType(t))
    } elif (t.kind == CXTypeKind.FunctionProto || t.kind == CXTypeKind.FunctionNoProto) {
        // a parameter's type is its own declaration's, a cursor under the declarator's
        register_typeof(d, clang_getResultType(t))
    } else {
        var bare = clang_getUnqualifiedType(t)
        let spelled = string(clang_getTypeSpelling(bare))
        if (spelled |> starts_with(TYPEOF)) {
            var named = clang_getCanonicalType(bare)
            let canonical = string(clang_getTypeSpelling(named))
            let earlier = d.typeof_spellings?[spelled] ?? canonical
            d.typeof_spellings[spelled] = earlier == canonical ? canonical : ""
        }
    }
}

// the `typeof`s of cursor `c` when it spells a type: a declaration, a cast, a compound literal,
// the type operand of a `sizeof` or an `_Alignof` (a `va_arg`'s is its node's type)
def private register_typeof_site(var d : Dumper; var c : CXCursor; kind : CXCursorKind) {
    if (kind == CXCursorKind.UnaryExpr) {
        register_typeof_operands(d, c)
        return
    }
    if (clang_isDeclaration(kind) != 0u || kind == CXCursorKind.CStyleCastExpr || kind == CXCursorKind.CompoundLiteralExpr) {
        var t = kind == CXCursorKind.TypedefDecl ? clang_getTypedefDeclUnderlyingType(c) : clang_getCursorType(c)
        register_typeof(d, t)
        // the whole spelling too: a `typeof` of an array or a function under a declarator has
        // no text of its own in its place, the whole type's canonical spelling does
        let spelled = string(clang_getTypeSpelling(t))
        if (find(spelled, TYPEOF) >= 0) {
            let canonical = string(clang_getTypeSpelling(clang_getCanonicalType(t)))
            let earlier = d.typeof_spellings?[spelled] ?? canonical
            d.typeof_spellings[spelled] = earlier == canonical ? canonical : ""
            if (clang_isDeclaration(kind) != 0u) {
                let site = "{cursor_key(d, c)}|{spelled}"
                let at_site = d.typeof_decls?[site] ?? canonical
                d.typeof_decls[site] = at_site == canonical ? canonical : ""
            }
        }
    }
}

// the canonical types of the `typeof (e)` operands in the type operand of `sizeof`-like cursor
// `c`, in source order, by its key: the JSON leaves the operand's expressions out
def private register_typeof_operands(var d : Dumper; var c : CXCursor) {
    var found : array<string>
    clang_visitChildren(c) $(var kid, _parent) {
        // a direct child that a `typeof` spells is in the type operand, as an expression
        // operand's own `typeof` is under it
        if (follows_typeof(d, kid)) {
            found |> push(string(clang_getTypeSpelling(clang_getCanonicalType(clang_getCursorType(kid)))))
        }
        return CXChildVisitResult.Continue
    }
    if (empty(found)) {
        return
    }
    let site = extent_key(d, c)
    let joined = join(found, "\n")
    let earlier = d.typeof_operands?[site] ?? joined
    d.typeof_operands[site] = earlier == joined ? joined : "?"
    // each instance's too, the operator a trait (`instance_key`): two inclusions of one file
    // spell two operands at one key
    d.typeof_operands[instance_key(d, d.trait_instances, c)] = joined
}

// whether expression `kid` is the operand of a `typeof`, `__typeof__` or `__typeof` as the file or
// a macro's body spells it, the word right before it: clang's operand of `typeof(e)` is `(e)`
def private follows_typeof(var d : Dumper; var kid : CXCursor) : bool {
    var spelled_file, expanded_file : CXFile
    var line, column, spelled, expanded : uint
    var start = clang_getRangeStart(clang_getCursorExtent(kid))
    clang_getSpellingLocation(start, safe_addr(spelled_file), safe_addr(line), safe_addr(column), safe_addr(spelled))
    clang_getExpansionLocation(start, safe_addr(expanded_file), safe_addr(line), safe_addr(column), safe_addr(expanded))
    // a macro's expansion whose first token is the operand (`typeof P(x)`) follows the word in
    // the file that invokes it
    return word_before(d, file_name(d.clang_names, spelled_file), int(spelled)) || word_before(d, file_name(d.clang_names, expanded_file), int(expanded))
}

// whether a `typeof` word ends right before offset `offset` of file `name`, spaces between
def private word_before(var d : Dumper; name : string; offset : int) : bool {
    if (!key_exists(d.source_texts, name)) {
        d.source_texts[name] = stat(name).is_reg ? fread(name) : ""
    }
    var hit = false
    peek_data(d.source_texts[name]) $(view) {
        var at = min(offset, length(view)) - 1
        while (at >= 0 && is_white_space(int(view[at]))) {
            at--
        }
        let word_end = at + 1
        while (at >= 0 && (is_alpha(int(view[at])) || is_number(int(view[at])) || view[at] == uint8('_'))) {
            at--
        }
        let word = slice(view, at + 1, word_end)
        hit = word == "typeof" || word == "__typeof__" || word == "__typeof"
    }
    return hit
}

// the same over every cursor of the unit, the files outside the program included: a header's
// declaration can spell a `typeof` a program expression's type then carries, and a spelling
// resolves only when every place that spells it names one type
def private note_typeofs(var d : Dumper; var c : CXCursor) {
    clang_visitChildren(c) $(var kid, _parent) {
        register_typeof_site(d, kid, clang_getCursorKind(kid))
        return CXChildVisitResult.Recurse
    }
}

// clang's value of `sizeof`-like expression `c`, where its evaluator folds one: the preferred
// alignment GNU `__alignof` asks for, a declaration's own (`__alignof__(f)` of an `aligned`
// function) included, is clang's to give. Two at one key (one macro expansion spelling both from
// one token, or two inclusions of one file) that clang values apart are each their instance's
def private register_trait_value(var d : Dumper; var c : CXCursor) {
    if (d.unwritten_exprs > 0) {
        // a designation's index or a type operand's expression: the dump holds no node of it
        return
    }
    let instance = instance_key(d, d.trait_instances, c)
    var res = clang_Cursor_Evaluate(c)
    if (res == null) {
        return
    }
    if (clang_EvalResult_getKind(res) == CXEvalResultKind.Int) {
        let v = clang_EvalResult_getAsLongLong(res)
        let key = cursor_key(d, c)
        if ((d.trait_by_loc?[key] ?? v) != v) {
            d.trait_splits |> insert(key)
        }
        d.trait_by_loc[key] = v
        d.trait_by_instance[instance] = v
    }
    clang_EvalResult_dispose(res)
}

// clang's value of trait node `js` (`what`) into `v` (`register_trait_value`): the key's, and where
// its instances differ, the node's instance's; false with the error set where libclang gives none
def private clang_trait_value(var d : Dumper; js : JsonValue?; at : CirLoc; what : string; var v : int64&) : bool {
    let key = node_key(d, js)
    if (key_exists(d.trait_splits, key)) {
        let instance = node_instance_key(d, d.trait_instances, "`{what}`", js, at)
        if (empty(instance)) {
            return false
        }
        if (!key_exists(d.trait_by_instance, instance)) {
            fail(d, "`{what}`: libclang gives no value at this location", at)
            return false
        }
        v = d.trait_by_instance?[instance] ?? 0l
        return true
    }
    if (!key_exists(d.trait_by_loc, key)) {
        fail(d, "`{what}`: libclang gives no value at this location", at)
        return false
    }
    v = d.trait_by_loc?[key] ?? 0l
    return true
}

// clang's value of an expression cursor `c` into `v`, where its evaluator folds an integer
def private evaluated_int(var c : CXCursor; var v : int64&) : bool {
    var res = clang_Cursor_Evaluate(c)
    if (res == null) {
        return false
    }
    let folded = clang_EvalResult_getKind(res) == CXEvalResultKind.Int
    if (folded) {
        v = clang_EvalResult_getAsLongLong(res)
    }
    clang_EvalResult_dispose(res)
    return folded
}

// clang's values of a case label (`register_case_value`): its ends converted to the controlling
// type, and a plain label's source value where its type is signed (`label_value`)
struct CaseValue {
    lo : int64
    hi : int64
    source : int64
    source_signed : bool
}

// a `__builtin_constant_p` call of a case label in the unit's preprocessed text: the byte range
// of its text there and Sema's answer in the label's constant context
struct CaseRewrite {
    begin : int
    end : int
    answer : int
}

// the walks of case labels (`walk_case_values`): the unit's, the preprocessed text's that notes
// the calls to overwrite, and the overwritten text's that reads the labels' values
let REFOLD_NONE = 0
let REFOLD_NOTE = 1
let REFOLD_READ = 2

// a value of a case label's constant-context fold (`context_value`): an integer, an address
// counted from the null pointer included, a floating value, or an address into a string literal,
// which only `__builtin_constant_p` reads
let CV_INT = 0
let CV_FLOAT = 1
let CV_STRING = 2

struct ContextValue {
    k : int
    i : int64
    f : double
}

// one expression cursor of a static-storage initializer (`record_fold_node`): its kind's spelling,
// a binary operator's spelling, its type's tag (`fold_tag`) and canonical spelling, its first
// token's key, clang's fold where it has one, its expression operands' indices, how many other
// children it has, and its shape (`cursor_shape`)
struct FoldNode {
    kind : string
    op : string
    tag : string
    type_name : string
    begin : string
    folded : bool
    value : ContextValue
    kids : array<int>
    others : int
    shape : string
    // a `__builtin_types_compatible_p` or a `__builtin_classify_type` call, whose value clang gives
    // by the instance (`register_trait_value`)
    valued_trait : bool
    // a reference to a function or a static-storage array, or the address of a function or of a
    // static-storage variable: an address constant (`constant_item`)
    static_address : bool
}

// one expression cursor of a function's full expression (`register_condition_folds`): its kind's
// spelling, a binary operator's spelling, whether it is a `!` or an `__extension__`, its expression
// operands' indices, how many other children it has, and the value it is written as where it has one
struct CondNode {
    kind : string
    op : string
    lnot : bool
    extension : bool
    kids : array<int>
    others : int
    folds : bool
    value : int64
    // a read of a variable whose initializer comes after the function clang generates at its definition
    late : bool
    // its first token (`note_list_items`)
    at : string
}

// the fold a dump node is paired with (`pair_folds`): the cursor's type tag and clang's value
struct PairedFold {
    tag : string
    value : ContextValue
}

// the width and signedness of integer type `t` (an enum's, its underlying type's; `_Bool` one
// bit, a pointer 64 unsigned bits), false for any other type
def private int_shape(var t : CXType; var w : int&; var is_signed : bool&) : bool {
    var ct = clang_getCanonicalType(t)
    if (ct.kind == CXTypeKind.Enum) {
        ct = clang_getCanonicalType(clang_getEnumDeclIntegerType(clang_getTypeDeclaration(ct)))
    }
    let k = ct.kind
    is_signed = k == CXTypeKind.Char_S || k == CXTypeKind.SChar || k == CXTypeKind.Short || k == CXTypeKind.Int || k == CXTypeKind.Long || k == CXTypeKind.LongLong || k == CXTypeKind.Int128
    let is_unsigned = k == CXTypeKind.Bool || k == CXTypeKind.Char_U || k == CXTypeKind.UChar || k == CXTypeKind.UShort || k == CXTypeKind.UInt || k == CXTypeKind.ULong || k == CXTypeKind.ULongLong || k == CXTypeKind.UInt128 || k == CXTypeKind.Pointer
    if (!is_signed && !is_unsigned) {
        // libclang's size of a builtin function's type crashes
        return false
    }
    w = k == CXTypeKind.Bool ? 1 : int(clang_Type_getSizeOf(ct)) * 8
    return w > 0
}

def private is_floating(var t : CXType) : bool {
    let k = clang_getCanonicalType(t).kind
    return k == CXTypeKind.Float || k == CXTypeKind.Double || k == CXTypeKind.LongDouble
}

// value `x` of type `from` converted to type `t` as C converts it (C11 6.3.1): an integer held in
// its width, a floating value truncated toward zero, which must fit; false where no constant
// results (an address into a string turned into an integer)
def private converted_value(var t : CXType; var from : CXType; x : ContextValue; var out : ContextValue&) : bool {
    var w = 0
    var is_signed = false
    if (is_floating(t)) {
        var fw = 0
        var from_signed = false
        let wide_unsigned = x.k == CV_INT && int_shape(from, fw, from_signed) && !from_signed && fw >= 64 && x.i < 0l
        let f = x.k == CV_FLOAT ? x.f : wide_unsigned ? double(uint64(x.i)) : double(x.i)
        out = ContextValue(k = CV_FLOAT, f = clang_getCanonicalType(t).kind == CXTypeKind.Float ? double(float(f)) : f)
        return x.k != CV_STRING
    }
    if (!int_shape(t, w, is_signed)) {
        return false
    }
    if (x.k == CV_STRING) {
        out = x
        return clang_getCanonicalType(t).kind == CXTypeKind.Pointer
    }
    if (x.k == CV_FLOAT) {
        let limit = w >= 64 ? 9223372036854775808.0lf : double(1l << int64(w - (is_signed ? 1 : 0)))
        let low = is_signed ? -limit : -1.0lf
        if (w > 1 && (x.f <= low - 1.0lf || x.f >= limit || (w >= 64 && !is_signed && x.f < 0.0lf))) {
            return false
        }
        out = ContextValue(k = CV_INT, i = w == 1 ? (x.f != 0.0lf ? 1l : 0l) : int64(x.f))
        return true
    }
    out = ContextValue(k = CV_INT, i = w == 1 ? (x.i != 0l ? 1l : 0l) : held_in(CirType(k = "int", w = w, is_signed = is_signed), x.i))
    return true
}

// whether floating value `x` converts to integer type `t` as C11 6.3.1.4 defines it: no NaN, no
// infinity, the truncation toward zero inside the type, any value for `_Bool`; the condition-fold
// guard's rule (`defined_operations`), where a constant context converts by `converted_value`
def private defined_conversion(var t : CXType; x : ContextValue) : bool {
    var w = 0
    var is_signed = false
    if (!int_shape(t, w, is_signed)) {
        return false
    }
    if (w == 1) {
        return true
    }
    // the truncation and the powers of two compare exactly in double, a float's and a 64-bit
    // long double's value included; an `__int128` target is held to the signed 64-bit range
    let whole = math::trunc(x.f)
    let bits = w > 64 ? 63 : w - (is_signed ? 1 : 0)
    let limit = 2.0lf * double(1ul << uint64(bits - 1))
    let low = is_signed ? -limit : 0.0lf
    return !is_nan(x.f) && whole >= low && whole < limit
}

// the expression children of cursor `c`, a cast's type reference left out
def private expr_kids(var c : CXCursor) : array<CXCursor> {
    var kids : array<CXCursor>
    clang_visitChildren(c) $(var kid, _parent) {
        if (clang_isExpression(clang_getCursorKind(kid)) != 0u) {
            kids |> push(kid)
        }
        return CXChildVisitResult.Continue
    }
    return <- kids
}

// the evaluator's fold of expression cursor `c` into `x`: an integer, a floating value or a string
def private evaluated_value(var c : CXCursor; var x : ContextValue&) : bool {
    var res = clang_Cursor_Evaluate(c)
    if (res == null) {
        return false
    }
    let kind = clang_EvalResult_getKind(res)
    if (kind == CXEvalResultKind.Int) {
        x = ContextValue(k = CV_INT, i = clang_EvalResult_getAsLongLong(res))
    } elif (kind == CXEvalResultKind.Float) {
        x = ContextValue(k = CV_FLOAT, f = clang_EvalResult_getAsDouble(res))
    } elif (kind == CXEvalResultKind.StrLiteral) {
        x = ContextValue(k = CV_STRING)
    }
    clang_EvalResult_dispose(res)
    return kind == CXEvalResultKind.Int || kind == CXEvalResultKind.Float || kind == CXEvalResultKind.StrLiteral
}

// the type tag of a static fold's key: `float`, `double` (`long double` is laid out as one,
// `frontend_flags`), or an integer's width and signedness (`register_static_folds`); empty for any
// other type
def private fold_tag(var t : CXType) : string {
    let k = clang_getCanonicalType(t).kind
    var w = 0
    var is_signed = false
    return k == CXTypeKind.Float ? "f32" : k == CXTypeKind.Double || k == CXTypeKind.LongDouble ? "f64" : k != CXTypeKind.Pointer && int_shape(t, w, is_signed) ? "i{w}{is_signed ? "s" : "u"}" : ""
}

// clang's folds of the arithmetic expressions under static-storage variable `c`: those that
// compute in floating point clang folds in the rounding mode a `#pragma STDC FENV_ROUND` sets
// there, where the program's run-time arithmetic is the default mode's, and an integer one its
// evaluator defines where C does not, a shift count past the width among them (`static_fold`):
// the initializer's cursor tree, by the variable's instance, which the dump joins to its own tree
// by position (`pair_folds`)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#static-folds")]
def private register_static_folds(var d : Dumper; var c : CXCursor) {
    if (!is_static_initialized(c)) {
        register_local_folds(d, c)
        return
    }
    note_fenv_round(d, cursor_loc(d, c).file)
    let var_key = cursor_key(d, c)
    let instance = "{var_key}#{d.static_vars_met?[var_key] ?? 0}"
    d.static_vars_met[var_key] = (d.static_vars_met?[var_key] ?? 0) + 1
    var nodes : array<FoldNode>
    if (!record_initializer(d, c, nodes)) {
        return
    }
    d.fold_trees[instance] <- nodes
    d.fold_order |> push(instance)
}

// clang's folds of the initializer of automatic variable `c`, by its instance, where clang's -O0
// build emits that initializer as its fold: a `const` non-volatile scalar whose initializer clang's
// evaluator folds (a read of it is the fold) and an array or record whose every item folds (copied
// from a constant); every other automatic initializer computes at run time (`local_fold_tree`)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#local-folds")]
def private register_local_folds(var d : Dumper; var c : CXCursor) {
    if (clang_Cursor_hasVarDeclGlobalStorage(c) == 1 || clang_Cursor_hasVarDeclExternalStorage(c) == 1 || clang_Cursor_isNull(clang_Cursor_getVarDeclInitializer(c)) == 1) {
        return
    }
    let var_key = cursor_key(d, c)
    let instance = "{var_key}#L{d.local_vars_met?[var_key] ?? 0}"
    d.local_vars_met[var_key] = (d.local_vars_met?[var_key] ?? 0) + 1
    var aggregate = false
    if (!local_fold_candidate(c, aggregate)) {
        return
    }
    note_fenv_round(d, cursor_loc(d, c).file)
    var nodes : array<FoldNode>
    var init <- expr_kids(c)
    if (local_fold_tree(d, c, nodes) && !evaluated_effect(init.back()) && constant_initializer(nodes, aggregate)) {
        d.fold_trees[instance] <- nodes
        d.local_constants |> insert(instance)
    }
}

// whether automatic variable `c` with an initializer is one whose initializer clang's -O0 build may
// emit as its fold: a `const` non-volatile scalar, or an array or record (`aggregate`)
def private local_fold_candidate(var c : CXCursor; var aggregate : bool&) : bool {
    var t = clang_getCursorType(c)
    let k = clang_getCanonicalType(t).kind
    aggregate = k == CXTypeKind.ConstantArray || k == CXTypeKind.Record
    return aggregate || (clang_isConstQualifiedType(t) != 0u && clang_isVolatileQualifiedType(t) == 0u)
}

// whether expression cursor `c` has a side effect where clang's evaluator meets one: a call it
// does not fold, an assignment, `++`, `--`, a statement expression, or a discarded operand (a
// comma's left one) it does not fold; an operand clang does not evaluate holds none: a `sizeof` or
// `_Alignof` operand, the arm of `?:` its folded condition does not take, the right operand of
// `&&` or `||` its folded left one decides (`register_local_folds`)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#local-folds")]
def private evaluated_effect(var c : CXCursor) : bool {
    let kind = clang_getCursorKind(c)
    var v : ContextValue
    if (kind == CXCursorKind.UnaryExpr) {
        return false
    } elif (kind == CXCursorKind.StmtExpr || kind == CXCursorKind.CompoundAssignOperator || (kind == CXCursorKind.CallExpr && !evaluated_value(c, v))) {
        return true
    }
    var kids <- expr_kids(c)
    if (kind == CXCursorKind.UnaryOperator) {
        let op = clang_getCursorUnaryOperatorKind(c)
        if (op == CXUnaryOperatorKind.CXUnaryOperator_PostInc || op == CXUnaryOperatorKind.CXUnaryOperator_PostDec || op == CXUnaryOperatorKind.CXUnaryOperator_PreInc || op == CXUnaryOperatorKind.CXUnaryOperator_PreDec) {
            return true
        }
    } elif (kind == CXCursorKind.BinaryOperator && length(kids) == 2) {
        let op = clang_getCursorBinaryOperatorKind(c)
        if (op == CXBinaryOperatorKind.CXBinaryOperator_Comma) {
            return !evaluated_value(kids[0], v) || evaluated_effect(kids[0]) || evaluated_effect(kids[1])
        } elif (int(op) >= int(CXBinaryOperatorKind.CXBinaryOperator_Assign)) {
            return true
        } elif (op == CXBinaryOperatorKind.CXBinaryOperator_LAnd || op == CXBinaryOperatorKind.CXBinaryOperator_LOr) {
            let decided = evaluated_value(kids[0], v) && v.k != CV_STRING && is_true(v) == (op == CXBinaryOperatorKind.CXBinaryOperator_LOr)
            return evaluated_effect(kids[0]) || (!decided && evaluated_effect(kids[1]))
        }
    } elif (kind == CXCursorKind.ConditionalOperator && length(kids) == 3 && evaluated_value(kids[0], v) && v.k != CV_STRING) {
        return evaluated_effect(kids[0]) || evaluated_effect(is_true(v) ? kids[1] : kids[2])
    }
    for (k in kids) {
        if (evaluated_effect(k)) {
            return true
        }
    }
    return false
}

// the fold tree of automatic variable `c`'s initializer into `nodes`; the static folds' flag stays as
// the unit's statics set it
def private local_fold_tree(var d : Dumper; var c : CXCursor; var nodes : array<FoldNode>) : bool {
    let missed = d.static_fold_missed
    let recorded = record_initializer(d, c, nodes)
    d.static_fold_missed = missed
    return recorded
}

// whether the initializer tree `nodes` is one clang emits as its fold: its root folds, or, for an
// aggregate initialized by a list or a compound literal's list, every item does (`constant_item`)
def private constant_initializer(nodes : array<FoldNode>; aggregate : bool) : bool {
    var root = 0
    while (aggregate && (nodes[root].kind == "CompoundLiteralExpr" || is_fold_wrapper(nodes[root])) && !empty(nodes[root].kids)) {
        root = nodes[root].kids.back()
    }
    if (!aggregate || nodes[root].kind != "InitListExpr") {
        return !aggregate && nodes[0].folded
    }
    return constant_item(nodes, root)
}

// whether item `n` of a constant aggregate's list is a constant: a value clang folds, a list or a
// compound literal of such items, a designation of one, a string literal, the address of a
// function or of a static-storage variable, or a conversion of a value of no arithmetic type
// (an array's or a function's decay, a null or integer pointer) to one of those
def private constant_item(nodes : array<FoldNode>; n : int) : bool {
    let node & = unsafe(nodes[n])
    if (node.folded || node.static_address || node.kind == "StringLiteral") {
        return true
    } elif (node.kind == "InitListExpr") {
        for (k in node.kids) {
            if (!constant_item(nodes, k)) {
                return false
            }
        }
        return true
    }
    let descends = node.kind == "CompoundLiteralExpr" || (is_designation(node) && node.type_name == "void") || (empty(node.tag) && (is_fold_wrapper(node) || node.kind == "ParenExpr" || node.kind == "CStyleCastExpr"))
    return descends && !empty(node.kids) && constant_item(nodes, node.kids.back())
}

// the fold tree of variable `c`'s initializer into `nodes`, false where it has none: the initializer
// as the walk meets it, the variable's last expression child (a cursor
// `clang_Cursor_getVarDeclInitializer` makes lacks the walk's context)
def private record_initializer(var d : Dumper; var c : CXCursor; var nodes : array<FoldNode>) : bool {
    var init : array<CXCursor>
    clang_visitChildren(c) $(var kid, _parent) {
        if (clang_isExpression(clang_getCursorKind(kid)) != 0u) {
            init |> push(kid)
        }
        return CXChildVisitResult.Continue
    }
    if (empty(init)) {
        return false
    }
    record_fold_node(d, init.back(), nodes)
    return true
}

// cursor `c` and the expressions under it appended to `nodes` in preorder, each with clang's fold
// where its type has a tag (`fold_tag`); its index
def private record_fold_node(var d : Dumper; var c : CXCursor; var nodes : array<FoldNode>) : int {
    let at = length(nodes)
    let kind = clang_getCursorKind(c)
    let binary = kind == CXCursorKind.BinaryOperator || kind == CXCursorKind.CompoundAssignOperator
    nodes |> emplace(FoldNode(kind = string(clang_getCursorKindSpelling(kind)), op = binary ? string(clang_getCursorSpelling(c)) : "", tag = fold_tag(clang_getCursorType(c)), type_name = string(clang_getTypeSpelling(clang_getCanonicalType(clang_getCursorType(c)))), begin = extent_key(d, c)))
    var x : ContextValue
    var folded = false
    if (!empty(nodes[at].tag)) {
        folded = evaluated_value(c, x) && x.k != CV_STRING
        // a static initializer is a constant context, where a `__builtin_constant_p` the evaluator
        // leaves unfolded has an answer (`context_value`)
        if (!folded && (calls_constant_p(c) || holds_constant_p(c))) {
            folded = context_value(c, x, false) && x.k != CV_STRING
        }
        var floating = is_floating(clang_getCursorType(c))
        for (sub in expr_kids(c)) {
            floating = floating || is_floating(clang_getCursorType(sub))
        }
        d.static_fold_missed = d.static_fold_missed || (floating && !folded)
        nodes[at].folded = folded
        nodes[at].value = x
    }
    nodes[at].valued_trait = (kind == CXCursorKind.UnexposedExpr && spells_types_compatible(d, c) && !wraps_own_location(c)) || (kind == CXCursorKind.CallExpr && string(clang_getCursorSpelling(c)) == CLASSIFY_TYPE)
    nodes[at].static_address = (kind == CXCursorKind.UnaryOperator || kind == CXCursorKind.DeclRefExpr) && static_address(c)
    var kids : array<int>
    var others = 0
    clang_visitChildren(c) $(var kid, _parent) {
        if (clang_isExpression(clang_getCursorKind(kid)) != 0u) {
            kids |> push(record_fold_node(d, kid, nodes))
        } else {
            others++
        }
        return CXChildVisitResult.Continue
    }
    if ((kind == CXCursorKind.CStyleCastExpr || kind == CXCursorKind.CompoundLiteralExpr) && length(kids) > 1) {
        // the expressions of the type a cast or a compound literal names (`__typeof__(e)`'s `e`,
        // an array bound) come before its operand: libclang exposes them, the dump does not
        others += length(kids) - 1
        kids |> erase(0, length(kids) - 1)
    }
    nodes[at].others = others
    nodes[at].kids <- kids
    nodes[at].shape = cursor_shape(nodes, at, folded && kind == CXCursorKind.IntegerLiteral ? "={x.i}" : "")
    return at
}

// whether expression cursor `c` is an address constant of a declaration (`FoldNode`): a reference
// to a function or a static-storage array, which decays to its address, or `&` of a reference to a
// function or a static-storage variable, through parentheses
def private static_address(var c : CXCursor) : bool {
    let kind = clang_getCursorKind(c)
    let kids <- expr_kids(c)
    if (kind == CXCursorKind.UnaryOperator && clang_getCursorUnaryOperatorKind(c) == CXUnaryOperatorKind.CXUnaryOperator_AddrOf && length(kids) == 1) {
        var operand = kids[0]
        while (clang_getCursorKind(operand) == CXCursorKind.ParenExpr) {
            var inner = clang_getNullCursor()
            clang_visitChildren(operand) $(var kid, _parent) {
                inner = kid
                return CXChildVisitResult.Break
            }
            operand = inner
        }
        return clang_getCursorKind(operand) == CXCursorKind.DeclRefExpr && static_declaration(clang_getCursorReferenced(operand), false)
    }
    return kind == CXCursorKind.DeclRefExpr && static_declaration(clang_getCursorReferenced(c), true)
}

// whether declaration `decl` is a function or a static-storage variable, an array where `of_array`
def private static_declaration(var decl : CXCursor; of_array : bool) : bool {
    let kind = clang_getCursorKind(decl)
    if (kind == CXCursorKind.FunctionDecl) {
        return true
    }
    return kind == CXCursorKind.VarDecl && clang_Cursor_hasVarDeclGlobalStorage(decl) == 1 && (!of_array || clang_getCanonicalType(clang_getCursorType(decl)).kind == CXTypeKind.ConstantArray)
}

// the shape of fold node `n`: its kind, operator, integer literal's value `value` and its operands'
// shapes, a wrapper (`is_fold_wrapper`) its operand's (`node_shape` gives a dump node's)
def private cursor_shape(nodes : array<FoldNode>; n : int; value : string) : string {
    if (is_fold_wrapper(nodes[n])) {
        return nodes[nodes[n].kids[0]].shape
    }
    // a `sizeof` or `_Alignof` is shaped without its operand (libclang exposes the expressions of a
    // type operand, `sizeof(char[n])`'s `n`, the dump does not), a list without its items (the two
    // forms differ; `cursor_places` takes its leaves)
    let kids <- [for (k in nodes[n].kind == "UnaryExpr" || nodes[n].kind == "InitListExpr" ? array<int>() : nodes[n].kids); nodes[k].shape]
    return "{nodes[n].kind}{nodes[n].op}{value}({join(kids, ",")})"
}

// whether fold node `n` is an implicit conversion, which libclang exposes as an `UnexposedExpr` of
// one operand and nothing else
def private is_fold_wrapper(n : FoldNode) : bool => n.kind == "UnexposedExpr" && length(n.kids) == 1 && n.others == 0

let FENV_ROUND = "FENV_ROUND"

// whether variable `c` has static storage and an initializer, as the dump's statics it folds
def private is_static_initialized(var c : CXCursor) : bool => clang_Cursor_hasVarDeclGlobalStorage(c) == 1 && clang_Cursor_isNull(clang_Cursor_getVarDeclInitializer(c)) == 0

// the program files the unit includes, read for `FENV_ROUND` (`note_fenv_round`)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#static-folds")]
def private note_included_pragmas(var d : Dumper; var root : CXCursor) {
    clang_visitChildren(root) $(var kid, _parent) {
        if (clang_getCursorKind(kid) == CXCursorKind.InclusionDirective) {
            let included = file_name(d.clang_names, clang_getIncludedFile(kid))
            if (in_program(d, included)) {
                note_fenv_round(d, included)
            }
        }
        return CXChildVisitResult.Continue
    }
}

// whether program file `name` spells `FENV_ROUND`, read once, into `d.fenv_round`: the files of the
// static-storage variables and every file the program includes
def private note_fenv_round(var d : Dumper; name : string) {
    d.fenv_round = d.fenv_round || spells_fenv_round(d, name)
}

// whether program file `name` spells `FENV_ROUND`, its text read once
def private spells_fenv_round(var d : Dumper; name : string) : bool {
    if (!key_exists(d.source_texts, name)) {
        d.source_texts[name] = stat(name).is_reg ? fread(name) : ""
    }
    return find(d.source_texts[name], FENV_ROUND) >= 0
}
let FENV_ACCESS = "FENV_ACCESS"

// the name the preprocessed text of the unit is parsed under for its static folds, beside the main
// file (`refold_static_folds`)
let STATIC_FOLDS_SUFFIX = ".static-folds.i"

// the static folds the evaluator refused under `#pragma STDC FENV_ACCESS ON`, which leaves clang's
// fold of a static initializer as it is (the -O0 build's globals are alike without it): the unit's
// preprocessed text (`clang -E -dD` under the unit's flags), where every such pragma, a `_Pragma` or
// a macro's among them, is a line of its own, parsed again with each pragma's `FENV_ACCESS` blanked
// (`access_pragmas_blanked`); its trees are joined to the unit's by the walk's order (`join_refolds`)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#static-folds")]
def private refold_static_folds(var d : Dumper; var idx : CXIndex; clang : string; frontend : array<string>; args : array<string>) {
    var text : string
    var cmd <- [clang, "-E", "-dD"]
    cmd |> push_from(args, [d.clang_names.main])
    var trees : array<array<FoldNode>>
    if (run_and_capture(cmd, text, 120.0) == 0 && refold_preprocessed(d, idx, access_pragmas_blanked(text), frontend, trees)) {
        join_refolds(d, trees)
    }
}

// the fold trees of the static-storage variables of the program's files in preprocessed text `text`,
// in walk order, into `trees`; false where the parse fails
def private refold_preprocessed(var d : Dumper; var idx : CXIndex; text : string; frontend : array<string>; var trees : array<array<FoldNode>>) : bool {
    let name = "{spelled_absolute(d.c_path)}{STATIC_FOLDS_SUFFIX}"
    var inscope unsaved <- [CXUnsavedFile(Filename = name, Contents = text, Length = uint64(long_length(text)))]
    var unit = clang_parseTranslationUnit(idx, name, unsafe(addr(frontend[0])), length(frontend), unsafe(addr(unsaved[0])), 1u, 0u)
    if (unit == null) {
        return false
    }
    var failed = false
    for (i in urange(clang_getNumDiagnostics(unit))) {
        var diag = clang_getDiagnostic(unit, i)
        let severity = clang_getDiagnosticSeverity(diag)
        failed = failed || severity == CXDiagnosticSeverity.Error || severity == CXDiagnosticSeverity.Fatal
        clang_disposeDiagnostic(diag)
    }
    clang_visitChildren(clang_getTranslationUnitCursor(unit)) $(var kid, _parent) {
        if (!failed && clang_getCursorKind(kid) == CXCursorKind.VarDecl && is_static_initialized(kid) && in_program(d, clang_name(d.clang_names, presumed_file(kid)))) {
            var nodes : array<FoldNode>
            if (record_initializer(d, kid, nodes)) {
                trees |> emplace(nodes)
            }
        }
        return CXChildVisitResult.Recurse
    }
    clang_disposeTranslationUnit(unit)
    return !failed
}

// the file the line markers of preprocessed text name for cursor `c`'s place
def private presumed_file(var c : CXCursor) : string {
    var name : CXString
    var line, column : uint
    clang_getPresumedLocation(clang_getCursorLocation(c), safe_addr(name), safe_addr(line), safe_addr(column))
    return string(name)
}

// the folds of trees `trees` taken into the unit's trees, the `i`-th into `d.fold_order[i]`'s, where
// the two walks met as many variables and every node pair agrees in kind, operator and operands:
// one token stream gives one tree, so a disagreement leaves every unit fold as it was
def private join_refolds(var d : Dumper; var trees : array<array<FoldNode>>) {
    if (refolds_agree(d, d.fold_order, trees)) {
        take_refolds(d, d.fold_order, trees)
    }
}

// whether trees `trees` and the trees of `order`'s instances ("" for none) are as many and agree
// node by node in kind, operator and operands: one token stream gives one tree
def private refolds_agree(var d : Dumper; order : array<string>; trees : array<array<FoldNode>>) : bool {
    if (length(trees) != length(order)) {
        return false
    }
    var agree = true
    for (instance, tree in order, trees) {
        get(d.fold_trees, instance) $(nodes) {
            agree = agree && length(nodes) == length(tree)
            for (i in range(agree ? length(nodes) : 0)) {
                agree = agree && nodes[i].kind == tree[i].kind && nodes[i].op == tree[i].op && length(nodes[i].kids) == length(tree[i].kids) && nodes[i].others == tree[i].others
            }
        }
    }
    return agree
}

// the folds of trees `trees` taken into the trees of `order`'s instances
def private take_refolds(var d : Dumper; order : array<string>; var trees : array<array<FoldNode>>) {
    for (instance, tree in order, trees) {
        get(d.fold_trees, instance) $(var nodes) {
            for (node, fold in nodes, tree) {
                node.tag = fold.tag
                node.folded = fold.folded
                node.value = fold.value
            }
        }
    }
}

// preprocessed text `text` with the `FENV_ACCESS` of each `#pragma STDC FENV_ACCESS` line blanked:
// clang's preprocessor writes every pragma, a `_Pragma` operator's and a macro's included, as a line
// of its own spelled so, and no other line so (`refold_static_folds`)
def private access_pragmas_blanked(text : string) : string {
    let pragma = "\n#pragma STDC {FENV_ACCESS}"
    var blanked = false
    var inscope out : array<uint8>
    peek_data(text) $(b) {
        out |> reserve(length(b))
        for (ch in b) {
            out |> push(ch)
        }
        var at = find(text, pragma)
        while (at >= 0) {
            let past = at + length(pragma)
            if (past == length(b) || !is_word_char(int(b[past]))) {
                for (i in range(past - length(FENV_ACCESS), past)) {
                    out[i] = uint8(' ')
                }
                blanked = true
            }
            at = find(text, pragma, past)
        }
    }
    return blanked ? string(out) : text
}

def private is_word_char(ch : int) : bool => is_alpha(ch) || is_number(ch) || ch == '_'

def private bits_of(f : double) : uint64 => unsafe(reinterpret<uint64>(f))

// expression `x` of a static-storage initializer evaluated as the program's run-time arithmetic
// does, in the default rounding mode, into `v`; false where it holds anything but literals and
// the arithmetic, conversions and comparisons of numbers, or computes where das and clang part:
// a shift count past the width or negative, a division by zero or of a signed type's least value
// by -1.
// A node the dump already kept or wrote holds its recorded value (`static_fold`)
def private default_value(var d : Dumper; x : CirExpr?; var v : ContextValue&) : bool {
    let node = unsafe(reinterpret<uint64>(x))
    if (key_exists(d.static_values, node)) {
        v = d.static_values?[node] ?? ContextValue()
        return true
    }
    let ty & = unsafe(d.tu.types[x.t])
    let single = ty.k == "float" && ty.w == 32
    if (x.e == "float_lit") {
        var bits = 0ul
        let f = signaling_nan_bits(x.v, bits) ? unsafe(reinterpret<double>(bits)) : unsafe(crt::strtod(unsafe(reinterpret<uint8?>(x.v)), null))
        v = ContextValue(k = CV_FLOAT, f = single && !is_nan(f) ? double(float(f)) : f)
        return true
    } elif (x.e == "int_lit") {
        // an unsigned literal past `int64` holds its bits
        v = ContextValue(k = CV_INT, i = ty.k == "int" && !ty.is_signed ? int64(to_uint64(x.v)) : to_int64(x.v))
        return true
    } elif (x.e == "sizeof_v" || x.e == "alignof_v") {
        v = ContextValue(k = CV_INT, i = int64(x.trait_v))
        return true
    }
    var a : ContextValue
    if (x.e == "un" && (x.op == "neg" || x.op == "plus") && default_value(d, x.a, a)) {
        v = x.op == "plus" ? a : a.k == CV_FLOAT ? ContextValue(k = CV_FLOAT, f = -a.f) : ContextValue(k = CV_INT, i = held_in(ty, -a.i))
        return true
    } elif (x.e == "un" && x.op == "bnot" && default_value(d, x.a, a) && a.k == CV_INT) {
        v = ContextValue(k = CV_INT, i = held_in(ty, ~a.i))
        return true
    } elif (x.e == "un" && x.op == "not" && default_value(d, x.a, a) && a.k != CV_STRING) {
        v = ContextValue(k = CV_INT, i = is_true(a) ? 0l : 1l)
        return true
    } elif (x.e == "bin") {
        return default_binary(d, x, single, v) || default_integer_binary(d, x, ty, v)
    } elif (x.e == "cast" && default_value(d, x.a, a)) {
        return default_conversion(ty, a, v)
    } elif (x.e == "cond" && ty.k == "int" && default_value(d, x.c, a) && a.k != CV_STRING) {
        return default_value(d, is_true(a) ? x.a : x.b, v)
    }
    return false
}

let private LEAST_INT64 = -9223372036854775807l - 1l

def private is_true(a : ContextValue) : bool => a.k == CV_FLOAT ? a.f != 0.0lf : a.i != 0l

// binary node `x` of integer operands, of result type `ty`, evaluated as das computes it into `v`
// (`default_value`): false for a shift count past the left operand's width or negative, which
// das shifts as the hardware does and clang's fold does not, and for a division by zero or of a
// signed type's least value by -1 (`%` gives 0 in both)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#integer-folds")]
def private default_integer_binary(var d : Dumper; x : CirExpr?; ty : CirType; var v : ContextValue&) : bool {
    var a, b : ContextValue
    if (!default_value(d, x.a, a) || !default_value(d, x.b, b)) {
        return false
    }
    if (x.op == "land" || x.op == "lor") {
        v = ContextValue(k = CV_INT, i = (x.op == "land" ? is_true(a) && is_true(b) : is_true(a) || is_true(b)) ? 1l : 0l)
        return a.k != CV_STRING && b.k != CV_STRING
    }
    if (a.k != CV_INT || b.k != CV_INT) {
        return false
    }
    let at & = unsafe(d.tu.types[x.a.t])
    var r = 0l
    if (x.op == "shl" || x.op == "shr") {
        if (!integer_shift(at, x.op, a.i, b.i, r)) {
            return false
        }
    } elif (x.op == "div" || x.op == "rem") {
        if (!integer_division(at, x.op, a.i, b.i, r)) {
            return false
        }
    } elif (!integer_arithmetic(at, x.op, a.i, b.i, r)) {
        return false
    }
    v = ContextValue(k = CV_INT, i = held_in(ty, r))
    return true
}

// whether operands of type `at` are unsigned and 64 bits wide, which das computes on `uint64`
def private is_wide_unsigned(at : CirType) : bool => at.k == "int" && !at.is_signed && at.w >= 64

// shift `op` of `a` of type `at` by `b` into `r` (`default_integer_binary`): false for a count past
// the width or negative
def private integer_shift(at : CirType; op : string; a, b : int64; var r : int64&) : bool {
    if (at.k != "int" || b < 0l || b >= int64(at.w)) {
        return false
    }
    r = op == "shl" ? a << b : is_wide_unsigned(at) ? int64(uint64(a) >> uint64(b)) : a >> b
    return true
}

// division or remainder `op` of `a` of type `at` by `b` into `r` (`default_integer_binary`): false
// for a division by zero or of the signed type's least value by -1
def private integer_division(at : CirType; op : string; a, b : int64; var r : int64&) : bool {
    // das refuses the least value of a signed type divided by -1, the hardware's overflow
    if (b == 0l || (op == "div" && at.is_signed && b == -1l && a == (at.w >= 64 ? LEAST_INT64 : -(1l << int64(at.w - 1))))) {
        return false
    }
    let ua = uint64(a)
    let ub = uint64(b)
    r = is_wide_unsigned(at) ? int64(op == "div" ? ua / ub : ua % ub) : op == "div" ? a / b : a % b
    return true
}

// arithmetic, bitwise or comparison `op` of `a` and `b` of type `at` into `r`
// (`default_integer_binary`): false for any other operator
def private integer_arithmetic(at : CirType; op : string; a, b : int64; var r : int64&) : bool {
    if (op == "add" || op == "sub" || op == "mul" || op == "band" || op == "bor" || op == "bxor") {
        r = op == "add" ? a + b : op == "sub" ? a - b : op == "mul" ? a * b : op == "band" ? a & b : op == "bor" ? a | b : a ^ b
        return true
    } elif (op == "lt" || op == "gt" || op == "le" || op == "ge" || op == "eq" || op == "ne") {
        let wide_unsigned = is_wide_unsigned(at)
        let lt = wide_unsigned ? uint64(a) < uint64(b) : a < b
        let gt = wide_unsigned ? uint64(a) > uint64(b) : a > b
        let holds = op == "lt" ? lt : op == "gt" ? gt : op == "le" ? !gt : op == "ge" ? !lt : op == "eq" ? a == b : a != b
        r = holds ? 1l : 0l
        return true
    }
    return false
}

// binary node `x` of floating operands evaluated in the default mode into `v` (`default_value`)
def private default_binary(var d : Dumper; x : CirExpr?; single : bool; var v : ContextValue&) : bool {
    var a, b : ContextValue
    if (default_value(d, x.a, a) && default_value(d, x.b, b) && a.k == CV_FLOAT && b.k == CV_FLOAT) {
        // `float` operands computed in `double` round to the `float` result exactly once
        let f = x.op == "add" ? a.f + b.f : x.op == "sub" ? a.f - b.f : x.op == "mul" ? a.f * b.f : x.op == "div" ? a.f / b.f : 0.0lf
        let r = x.op == "lt" ? a.f < b.f : x.op == "gt" ? a.f > b.f : x.op == "le" ? a.f <= b.f : x.op == "ge" ? a.f >= b.f : x.op == "eq" ? a.f == b.f : a.f != b.f
        if (x.op == "add" || x.op == "sub" || x.op == "mul" || x.op == "div") {
            v = ContextValue(k = CV_FLOAT, f = single ? double(float(f)) : f)
            return true
        } elif (x.op == "lt" || x.op == "gt" || x.op == "le" || x.op == "ge" || x.op == "eq" || x.op == "ne") {
            v = ContextValue(k = CV_INT, i = r ? 1l : 0l)
            return true
        }
    }
    return false
}

// value `a` converted to type `ty` as the default mode converts it into `v` (`default_value`)
def private default_conversion(ty : CirType; a : ContextValue; var v : ContextValue&) : bool {
    let single = ty.k == "float" && ty.w == 32
    if (ty.k == "float") {
        // an integer past 2^53 would round twice through `double`
        if (a.k == CV_INT && (a.i > (1l << 53l) || a.i < -(1l << 53l))) {
            return false
        }
        let f = a.k == CV_FLOAT ? a.f : double(a.i)
        v = ContextValue(k = CV_FLOAT, f = single ? double(float(f)) : f)
        return true
    } elif (ty.k == "int" && a.k == CV_FLOAT && a.f > -9.2e18lf && a.f < 9.2e18lf) {
        v = ContextValue(k = CV_INT, i = int64(a.f))
        return true
    } elif (ty.k == "int" && a.k == CV_INT) {
        v = ContextValue(k = CV_INT, i = held_in(ty, a.i))
        return true
    }
    return false
}

// node `x` the dump gives for `js` in a static-storage initializer, or clang's fold of it as a
// literal where the program's default-mode evaluation of `x` gives another value or none: for an
// integer arithmetic node and a conversion of a floating operand to an integer always, for a
// floating one in a unit spelling `FENV_ROUND`. The fold is
// the one `pair_folds` paired `js` with; a node that needs one and has none leaves it to the
// nearest paired node enclosing it, which `pending` (the count of such nodes before `js`) tells
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#static-folds")]
def private static_fold(var d : Dumper; js : JsonValue?; var x : CirExpr?; pending : int) : CirExpr? {
    if (x.e == "float_lit" || x.e == "int_lit") {
        return x
    }
    let ty & = unsafe(d.tu.types[x.t])
    // an enum takes the fold of a conversion from a floating operand (`converts_apart`)
    let tag = ty.k == "float" ? "f{ty.w}" : ty.k == "int" ? "i{ty.w}{ty.is_signed ? "s" : "u"}" : ty.k == "enum" && x.e == "cast" && is_floating_node(d, x.a) ? "i{d.tu.target.int_w}{ty.is_signed ? "s" : "u"}" : ""
    let paired = d.node_folds?[unsafe(reinterpret<uint64>(js))] ?? PairedFold()
    var own : ContextValue
    let computed = default_value(d, x, own)
    var folded = paired.value
    if ((empty(tag) || paired.tag != tag) && (computed || !evaluated_alone(d, x, folded))) {
        d.fold_pending += needs_fold(d, x, computed, own) ? 1 : 0
        return x
    }
    // a floating builtin call clang folds (`__builtin_nan("5")`) is its fold: it has no run-time
    // counterpart to keep
    let builtin = x.e == "call" && ty.k == "float"
    if (d.fold_pending == pending && !builtin) {
        if (computed) {
            // a NaN is written as its bits: das's own folding of the expression may part from the
            // hardware's (`NaN * -1.0` read as a negation flips the sign clang's fold keeps)
            if (own.k == folded.k && own.i == folded.i && (own.k == CV_INT || (bits_of(own.f) == bits_of(folded.f) && !is_nan(own.f))) && !converts_apart(d, x)) {
                return held_value(d, x, folded)
            }
        } elif (computes_in_integers(d, x) ? !INTEGER_ARITHMETIC |> has_value(x.e) : !d.fenv_round && !converts_apart(d, x)) {
            // an operand clang's fold reads as das does: an enumerator, `offsetof`, a reference
            return held_value(d, x, folded)
        }
    }
    // the nodes under this one that needed a fold take this one's
    d.fold_pending = pending
    var lit = fold_literal(d, x.t, folded)
    lit.macro = x.macro
    return held_value(d, lit, folded)
}

// value `folded` as a literal of type `t`; an enum's is its `int` or `unsigned int` literal
// converted to the enum
def private fold_literal(var d : Dumper; t : int; folded : ContextValue) : CirExpr? {
    let is_enum = d.tu.types[t].k == "enum"
    let is_signed = d.tu.types[t].is_signed
    let int_t = is_enum ? int_type(d, d.tu.target.int_w, is_signed, is_signed ? "int" : "unsigned int") : t
    var lit = folded.k == CV_FLOAT ? new CirExpr(e = "float_lit", t = t, v = hex_of(folded.f)) : new CirExpr(e = "int_lit", t = int_t, v = int_lit_text(folded.i, bits_of_value(d, int_t), is_signed))
    return is_enum ? new CirExpr(e = "cast", t = t, cast_kind = "IntegralCast", explicit_cast = true, a = lit) : lit
}

// clang's `ConstRoundingMode` of a block in round-to-nearest (`dump_compound`)
let private ROUND_TO_NEAREST = 1l

// node `x` of a function's expression outside constrained floating point (`dump_compound`), or
// clang's fold of it where it is a floating operation of constant operands that computes a NaN:
// the -O0 build folds it, as every floating operation of constant operands there, an invalid
// operation to the positive quiet NaN, where the hardware's (and das's) gives the negative one, and
// an operation of a NaN operand to that operand, which das's own folding may negate (`NaN * -1.0`);
// every other such fold is the default mode's value das computes alike
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#local-folds")]
def private invalid_operation_fold(var d : Dumper; var x : CirExpr?) : CirExpr? {
    if (x.e != "bin" || !is_floating_node(d, x) || !(x.op == "add" || x.op == "sub" || x.op == "mul" || x.op == "div")) {
        return x
    }
    var budget = CONSTANT_OPERAND_NODES
    if (!constant_operand(d, x.a, budget) || !constant_operand(d, x.b, budget)) {
        return x
    }
    var a, b, v : ContextValue
    if (!default_value(d, x.a, a) || !default_value(d, x.b, b) || !default_value(d, x, v) || v.k != CV_FLOAT || !is_nan(v.f)) {
        return x
    }
    // a NaN operand is the result, the left one first, its sign and payload kept
    let folded = a.k == CV_FLOAT && is_nan(a.f) ? a.f : b.k == CV_FLOAT && is_nan(b.f) ? b.f : unsafe(reinterpret<double>(DEFAULT_NAN_BITS))
    var lit = new CirExpr(e = "float_lit", t = x.t, v = hex_of(folded))
    lit.macro = x.macro
    return lit
}

// the most nodes `constant_operand` reads under one operand, which keeps the check linear
let private CONSTANT_OPERAND_NODES = 64

// clang's fold of an invalid floating operation: the positive quiet NaN, payload zero
let private DEFAULT_NAN_BITS = 0x7ff8000000000000ul

// whether operand `x` is built of literals, `sizeof`, direct reads of a `const` scalar local
// clang folds (`read_fold`), negations, conversions and the four operations alone
// (`invalid_operation_fold`), within `budget` nodes
def private constant_operand(d : Dumper; x : CirExpr?; var budget : int&) : bool {
    budget--
    if (x == null || budget < 0) {
        return false
    }
    if (x.e == "float_lit" || x.e == "int_lit" || x.e == "sizeof_v" || x.e == "alignof_v" || key_exists(d.static_values, unsafe(reinterpret<uint64>(x)))) {
        return true
    } elif (x.e == "un" && (x.op == "neg" || x.op == "plus") || x.e == "cast") {
        return constant_operand(d, x.a, budget)
    }
    return x.e == "bin" && constant_operand(d, x.a, budget) && constant_operand(d, x.b, budget)
}

// whether node `x` of a static initializer, which `pair_folds` paired with no fold, may compute
// in das another value than clang's fold (`static_fold`): a floating node in a unit spelling
// `FENV_ROUND` or of a NaN value, a conversion of a floating operand to an integer type of a value
// not finite or outside the type, an integer arithmetic node whose operands das computes and which
// itself it does not (a shift count out of range, a division by zero or of the least value by -1)
def private needs_fold(var d : Dumper; x : CirExpr?; computed : bool; own : ContextValue) : bool {
    if (!INTEGER_ARITHMETIC |> has_value(x.e) || (x.e == "un" && x.op != "neg" && x.op != "plus" && x.op != "not" && x.op != "bnot")) {
        // an address or a load computes nothing
        return false
    } elif (!computes_in_integers(d, x)) {
        let floating = is_floating_node(d, x) || is_floating_node(d, x.a) || is_floating_node(d, x.b) || is_floating_node(d, x.c)
        return floating && (d.fenv_round || (computed && own.k == CV_FLOAT && is_nan(own.f)) || converts_apart(d, x))
    }
    var v : ContextValue
    if (!computed && x.e == "bin" && SHIFT_OR_DIVISION |> has_value(x.op) && !default_value(d, x.a, v) && default_value(d, x.b, v) && v.k == CV_INT) {
        // a left operand das does not compute (an `offsetof` or an enumerator paired with no fold)
        // under a count or a divisor where das and clang part whatever it holds
        var r = 0l
        return x.op == "shl" || x.op == "shr" ? !integer_shift(d.tu.types[x.a.t], x.op, 0l, v.i, r) : v.i == 0l || v.i == -1l
    }
    return !computed && (x.a == null || default_value(d, x.a, v)) && (x.b == null || default_value(d, x.b, v)) && (x.c == null || default_value(d, x.c, v))
}

let private SHIFT_OR_DIVISION <- ["shl", "shr", "div", "rem"]

// whether node `x` converts a floating operand to an integer or enum type where das may compute
// another value than clang's fold (`needs_fold`, `static_fold`): das converts as the hardware does
// (an enum through `int`) and clang's fold saturates, where the operand is not finite or lies
// outside the type once truncated toward zero; a `_Bool` compares with zero in both
def private converts_apart(var d : Dumper; x : CirExpr?) : bool {
    let ty & = unsafe(d.tu.types[x.t])
    if (x.e != "cast" || (ty.k != "int" && ty.k != "enum") || ty.spell == "_Bool" || !is_floating_node(d, x.a)) {
        return false
    }
    var a : ContextValue
    let w = ty.k == "enum" ? d.tu.target.int_w : ty.w
    let is_signed = ty.k == "enum" || ty.is_signed
    let span = pow(2.0lf, double(is_signed ? w - 1 : w))
    return !default_value(d, x.a, a) || a.k != CV_FLOAT || !(a.f > (is_signed ? -span - 1.0lf : -1.0lf) && a.f < span)
}

// clang's evaluator's value of integer shift or division node `x`, whose operands the dump knows
// and das parts from clang over, into `v`, where libclang's evaluator outside a constant context
// gives the node no fold (an operand a `__builtin_constant_p` it answers in the static's constant
// context): a count past the width shifts by the width less one, a negative count the other way by
// its magnitude, and the least value divided by -1 is itself, its remainder 0 (`APSInt`'s ops)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#integer-folds")]
def private evaluated_alone(var d : Dumper; x : CirExpr?; var v : ContextValue&) : bool {
    var a, b : ContextValue
    if (x.e != "bin" || !SHIFT_OR_DIVISION |> has_value(x.op) || !default_value(d, x.a, a) || !default_value(d, x.b, b) || a.k != CV_INT || b.k != CV_INT) {
        return false
    }
    let at & = unsafe(d.tu.types[x.a.t])
    let bt & = unsafe(d.tu.types[x.b.t])
    if (at.k != "int" || d.tu.types[x.t].k != "int") {
        return false
    }
    var r = 0l
    if (x.op == "div" || x.op == "rem") {
        if (b.i == 0l) {
            return false
        }
        if (!integer_division(at, x.op, a.i, b.i, r)) {
            r = x.op == "div" ? a.i : 0l
        }
    } else {
        // an unsigned count past `int64` is past every width
        let negative = b.i < 0l && bt.is_signed
        var count = negative ? -b.i : b.i
        count = count < 0l || count >= int64(at.w) ? int64(at.w - 1) : count
        let op = negative ? (x.op == "shl" ? "shr" : "shl") : x.op
        if (!integer_shift(at, op, a.i, count, r)) {
            return false
        }
    }
    v = ContextValue(k = CV_INT, i = held_in(d.tu.types[x.t], r))
    return true
}

// the expression kinds libclang exposes as an `UnexposedExpr` (`pair_folds`)
let private UNEXPOSED_KINDS <- ["OffsetOfExpr", "TypeTraitExpr", "ChooseExpr", "BinaryConditionalOperator", "DesignatedInitExpr", "ImplicitValueInitExpr", "OpaqueValueExpr", "VAArgExpr"]

// the dump kinds of a trait over a type, whose operands, a type's nodes, libclang does not expose
// as expressions (`node_shape`, `node_places`)
let private TYPE_TRAIT_KINDS <- ["UnaryExprOrTypeTraitExpr", "OffsetOfExpr", "TypeTraitExpr"]

// the libclang kind of an expression whose dump kind is `kind` (`pair_folds`)
def private cursor_kind_of(kind : string) : string => kind == "MemberExpr" ? "MemberRefExpr" : kind == "UnaryExprOrTypeTraitExpr" ? "UnaryExpr" : UNEXPOSED_KINDS |> has_value(kind) ? "UnexposedExpr" : kind

// whether dump node `js` is an implicit node over one operand that libclang may not expose
def private is_dump_wrapper(js : JsonValue?) : bool {
    let kind = node_kind(js)
    return (kind == "ImplicitCastExpr" || kind == "ConstantExpr") && child_count(js) == 1
}

// the shape of dump node `js` as `cursor_shape` gives a cursor's
def private node_shape(js : JsonValue?) : string {
    if (is_dump_wrapper(js)) {
        return node_shape((js?["inner"] as _array)[0])
    }
    let kind = node_kind(js)
    let op = kind == "BinaryOperator" || kind == "CompoundAssignOperator" ? js?["opcode"] ?? "" : ""
    let value = kind == "IntegerLiteral" ? "={js?["value"] ?? ""}" : ""
    var inscope kids <- [for (kid in kind == "InitListExpr" || TYPE_TRAIT_KINDS |> has_value(kind) ? array<JsonValue?>() : inner_nodes(js)); node_shape(kid)]
    return "{cursor_kind_of(kind)}{op}{value}({join(kids, ",")})"
}

// the folds of dump node `js` and the nodes under it, joined by tree position to fold node `n` of
// `nodes` and the cursors under it: a node is paired with the cursor at its place where the two
// have one kind, operator and operand count, the implicit conversions either tree holds alone
// passed over; a node at a place where the trees part, and every node under it, is paired with
// none. An initializer list is paired leaf by leaf (`pair_list_items`)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#fold-join")]
def private pair_folds(var d : Dumper; js : JsonValue?; nodes : array<FoldNode>; n : int) {
    let dump_wrapper = is_dump_wrapper(js)
    let cursor_wrapper = is_fold_wrapper(nodes[n])
    if (dump_wrapper && cursor_wrapper && node_kind(js) == "ImplicitCastExpr") {
        give_fold(d, js, nodes[n])
        pair_folds(d, (js?["inner"] as _array)[0], nodes, nodes[n].kids[0])
        return
    } elif (dump_wrapper) {
        pair_folds(d, (js?["inner"] as _array)[0], nodes, n)
        return
    } elif (cursor_wrapper) {
        pair_folds(d, js, nodes, nodes[n].kids[0])
        return
    }
    let kind = node_kind(js)
    let op = kind == "BinaryOperator" || kind == "CompoundAssignOperator" ? js?["opcode"] ?? "" : ""
    let count = child_count(js)
    if (nodes[n].kind != cursor_kind_of(kind) || nodes[n].op != op || (length(nodes[n].kids) != count && kind != "InitListExpr")) {
        return
    }
    give_fold(d, js, nodes[n])
    if (kind == "InitListExpr") {
        pair_list_items(d, js, nodes, n)
        return
    }
    for (i in range(count)) {
        pair_folds(d, (js?["inner"] as _array)[i], nodes, nodes[n].kids[i])
    }
}

// the leaves of initializer list `js`, the dump's semantic form, paired with those of fold node
// `n`, libclang's syntactic form (`pair_folds`): the semantic form's leaves are the syntactic
// form's expressions themselves, wherever C places them (a designation, a range, elided braces,
// an anonymous member, a later item over an earlier one), so each is paired with the syntactic
// leaf of its shape, type and token places (`leaf_key`); leaves alike in all three are one token
// sequence of one type, so they hold the same folds, and any of them gives the item its folds
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#fold-join")]
def private pair_list_items(var d : Dumper; js : JsonValue?; nodes : array<FoldNode>; n : int) {
    var leaves : array<int>
    syntactic_leaves(nodes, n, leaves)
    // the leaves sorted by key, each key's leaves one run in their own order
    var inscope keyed <- [for (leaf in leaves); (cursor_leaf_key(nodes, leaf), leaf)]
    sort(keyed) <| cmp_by(_._0, _._1)
    var runs : table<string; int2>
    for (i, entry in count(), keyed) {
        let run = runs?[entry._0] ?? int2(i, i)
        runs[entry._0] = int2(run.x, i + 1)
    }
    var items : array<JsonValue?>
    semantic_leaves(js, items)
    for (item in items) {
        let run = runs?[node_leaf_key(d, item)] ?? int2(0, 0)
        var inscope alike <- run.y > run.x ? [for (i in range(run.x, run.y)); keyed[i]._1] : overriding_leaves(d, item, nodes, leaves)
        if (empty(alike)) {
            continue
        }
        let type_name = dump_type_name(item)
        var inscope typed <- [for (leaf in alike); leaf; where nodes[leaf].type_name == type_name]
        // a type spelled apart on the two sides leaves the leaves of its shape and places
        if (empty(typed)) {
            typed := alike
        }
        var inscope told <- told_apart(d, item, nodes, typed)
        if (!empty(told) && all_same_folds(nodes, told)) {
            pair_folds(d, item, nodes, told[0])
        }
    }
}

// the syntactic leaves of `leaves` that semantic leaf `item` takes where none has its key: a list
// under the item (a compound literal's) that designates one of its subobjects twice holds the
// tokens of the initializer the later one overrides, which the semantic form drops (C99 6.7.8p19),
// so the item's places are a part of the leaf's; a leaf of the item's shape differs from it only
// in its lists' items, which the shape leaves out
def private overriding_leaves(var d : Dumper; item : JsonValue?; nodes : array<FoldNode>; leaves : array<int>) : array<int> {
    var places : table<string>
    node_places(d, item, places)
    let shape = node_shape(item)
    return <- [for (leaf in leaves); leaf; where nodes[leaf].shape == shape && holds_places(nodes, leaf, places)]
}

// whether syntactic leaf `n` holds every place of `places` (`overriding_leaves`)
def private holds_places(nodes : array<FoldNode>; n : int; places : table<string>) : bool {
    var held : table<string>
    cursor_places(nodes, n, held)
    for (place in keys(places)) {
        if (!key_exists(held, place)) {
            return false
        }
    }
    return true
}

// the leaves of `typed` that semantic leaf `item` pairs with where their folds differ: tokens no
// node begins at, a type name (a cast's, a `sizeof`'s operand), which the nodes' types and the
// `sizeof` and `_Alignof` values tell (`pair_list_items`)
def private told_apart(var d : Dumper; item : JsonValue?; nodes : array<FoldNode>; typed : array<int>) : array<int> {
    if (all_same_folds(nodes, typed)) {
        return <- [for (leaf in typed); leaf]
    }
    let traits = node_traits(d, item)
    return <- [for (leaf in typed); leaf; where cursor_traits(nodes, leaf) == traits]
}

// the types of syntactic leaf `n` and the nodes under it in preorder, implicit conversions passed
// over, and the value of each `sizeof` and `_Alignof` (`pair_list_items`)
def private cursor_traits(nodes : array<FoldNode>; n : int) : string {
    var traits : array<string>
    add_cursor_traits(nodes, n, traits)
    return join(traits, ";")
}

def private add_cursor_traits(nodes : array<FoldNode>; n : int; var traits : array<string>) {
    if (is_fold_wrapper(nodes[n])) {
        add_cursor_traits(nodes, nodes[n].kids[0], traits)
        return
    }
    traits |> push(nodes[n].type_name)
    if (nodes[n].kind == "UnaryExpr" || nodes[n].valued_trait) {
        traits |> push(nodes[n].folded && nodes[n].value.k == CV_INT ? "={nodes[n].value.i}" : "=?")
    }
    if (nodes[n].kind == "UnaryExpr") {
        return
    }
    for (k in nodes[n].kind == "InitListExpr" ? array<int>() : nodes[n].kids) {
        add_cursor_traits(nodes, k, traits)
    }
}

// the traits of semantic leaf `js` as `cursor_traits` gives a syntactic leaf's: a `sizeof` or
// `_Alignof` valued as the dump will value it, its operand's type laid out as the dialect's
def private node_traits(var d : Dumper; js : JsonValue?) : string {
    var traits : array<string>
    let error = d.error
    add_node_traits(d, js, traits)
    d.error = error
    return join(traits, ";")
}

def private add_node_traits(var d : Dumper; js : JsonValue?; var traits : array<string>) {
    if (is_dump_wrapper(js)) {
        add_node_traits(d, (js?["inner"] as _array)[0], traits)
        return
    }
    let kind = node_kind(js)
    traits |> push(dump_type_name(js))
    if (kind == "UnaryExprOrTypeTraitExpr") {
        let trait = js?["name"] ?? ""
        let arg_type = js?["argType"]
        let at = loc_of(d, js)
        let of_t = type_from_qual(d, type_spelling(d, is_present(arg_type) || child_count(js) == 0 ? arg_type : (js?["inner"] as _array)[0]?["type"]), at)
        var value = of_t < 0 ? -1l : trait == "sizeof" ? type_size(d.tu, of_t) : trait == "alignof" ? int64(type_align(d.tu, of_t)) : -1l
        // GNU `__alignof__` is the preferred alignment, clang's to give (`dump_clang_trait`)
        if (trait == GNU_ALIGNOF && !clang_trait_value(d, js, at, "__alignof__", value)) {
            value = -1l
        }
        traits |> push(value < 0l ? "=?" : "={value}")
        return
    } elif (kind == "TypeTraitExpr" || (kind == "CallExpr" && child_count(js) > 0 && callee_is_builtin((js?["inner"] as _array)[0], CLASSIFY_TYPE))) {
        var v = 0l
        let valued = clang_trait_value(d, js, loc_of(d, js), kind == "TypeTraitExpr" ? TYPES_COMPATIBLE : CLASSIFY_TYPE, v)
        traits |> push(valued ? "={v}" : "=?")
        if (kind == "TypeTraitExpr") {
            // its operands are types, which the cursor holds no node of
            return
        }
    } elif (kind == "OffsetOfExpr") {
        // its member is no node's, and its cursor no trait's: no value tells two apart
        return
    }
    for (kid in kind == "InitListExpr" ? array<JsonValue?>() : inner_nodes(js)) {
        add_node_traits(d, kid, traits)
    }
}

// the canonical spelling of dump node `js`'s type, as `FoldNode.type_name` holds a cursor's
def private dump_type_name(js : JsonValue?) : string {
    let given = js?["type"]
    return is_present(given?["desugaredQualType"]) ? given?["desugaredQualType"] ?? "" : given?["qualType"] ?? ""
}

// the key of syntactic leaf `n` (`pair_list_items`): its shape and its tokens' places
def private cursor_leaf_key(nodes : array<FoldNode>; n : int) : string {
    var places : table<string>
    cursor_places(nodes, n, places)
    var inscope sorted <- [for (place in keys(places)); place]
    sort(sorted)
    return "{nodes[n].shape}|{join(sorted, ";")}"
}

// the key of semantic leaf `js` as `cursor_leaf_key` gives a syntactic leaf's
def private node_leaf_key(var d : Dumper; js : JsonValue?) : string {
    var places : table<string>
    node_places(d, js, places)
    var inscope sorted <- [for (place in keys(places)); place]
    sort(sorted)
    return "{node_shape(js)}|{join(sorted, ";")}"
}

// the first-token keys of fold node `n` and the nodes under it into `places`: a `sizeof`'s operand
// left out (`cursor_shape`), a list's leaves taken (`syntactic_leaves`), its designations not
def private cursor_places(nodes : array<FoldNode>; n : int; var places : table<string>) {
    if (nodes[n].kind == "InitListExpr") {
        var leaves : array<int>
        syntactic_leaves(nodes, n, leaves)
        for (leaf in leaves) {
            if (!is_designation(nodes[leaf])) {
                cursor_places(nodes, leaf, places)
            }
        }
        return
    }
    places |> insert(nodes[n].begin)
    if (nodes[n].kind != "UnaryExpr") {
        for (k in nodes[n].kids) {
            cursor_places(nodes, k, places)
        }
    }
}

// the first-token keys of dump node `js` and the nodes under it, as `cursor_places` gives a
// cursor's: a list's leaves (`semantic_leaves`), an implicit value of no token left out
def private node_places(var d : Dumper; js : JsonValue?; var places : table<string>) {
    let kind = node_kind(js)
    if (kind == "InitListExpr") {
        var items : array<JsonValue?>
        semantic_leaves(js, items)
        for (item in items) {
            if (!is_implicit_value(item)) {
                node_places(d, item, places)
            }
        }
        return
    }
    places |> insert(begin_key(d, js))
    if (!TYPE_TRAIT_KINDS |> has_value(kind)) {
        for (kid in inner_nodes(js)) {
            node_places(d, kid, places)
        }
    }
}

// whether dump node `js` is an implicit value of no token, under the implicit nodes over it (a
// compound literal's list in a static wraps its entries in a `ConstantExpr`)
def private is_implicit_value(js : JsonValue?) : bool => is_dump_wrapper(js) ? is_implicit_value((js?["inner"] as _array)[0]) : node_kind(js) == "ImplicitValueInitExpr"

// whether fold nodes `leaves` and the nodes under them hold the same folds
def private all_same_folds(nodes : array<FoldNode>; leaves : array<int>) : bool {
    for (leaf in leaves) {
        if (!same_folds(nodes, leaves[0], leaf)) {
            return false
        }
    }
    return true
}

// whether fold nodes `a` and `b` and the nodes under them hold the same folds
def private same_folds(nodes : array<FoldNode>; a, b : int) : bool {
    let x & = unsafe(nodes[a])
    let y & = unsafe(nodes[b])
    if (x.folded != y.folded || x.tag != y.tag || length(x.kids) != length(y.kids) || (x.folded && (x.value.k != y.value.k || x.value.i != y.value.i || bits_of(x.value.f) != bits_of(y.value.f)))) {
        return false
    }
    for (i, j in x.kids, y.kids) {
        if (!same_folds(nodes, i, j)) {
            return false
        }
    }
    return true
}

// the children of dump node `js` (`node_shape`)
def private inner_nodes(js : JsonValue?) : array<JsonValue?> {
    if (child_count(js) == 0) {
        return <- array<JsonValue?>()
    }
    return <- [for (kid in js?["inner"] as _array); unsafe(reinterpret<JsonValue?>(kid))]
}

// the entries of semantic initializer list `js`: its `inner`, or past the filler under its
// `array_filler` (`dump_init_list`)
def private list_entries(js : JsonValue?) : array<JsonValue?> {
    let filled = is_present(js?["array_filler"])
    let given = filled ? js?["array_filler"] : js?["inner"]
    if (given == null || !(given is _array)) {
        return <- array<JsonValue?>()
    }
    return <- [for (i in range(filled ? 1 : 0, length(given as _array))); unsafe(reinterpret<JsonValue?>((given as _array)[i]))]
}

// the items under syntactic initializer list `n` that are no list nor designation, into `leaves`
def private syntactic_leaves(nodes : array<FoldNode>; n : int; var leaves : array<int>) {
    for (k in nodes[n].kids) {
        if (nodes[k].kind == "InitListExpr") {
            syntactic_leaves(nodes, k, leaves)
            continue
        }
        leaves |> push(k)
        if (is_designation(nodes[k])) {
            let item = nodes[k].kids.back()
            if (nodes[item].kind == "InitListExpr") {
                syntactic_leaves(nodes, item, leaves)
            } else {
                leaves |> push(item)
            }
        }
    }
}

// whether fold node `n` may be a designation, an `UnexposedExpr` over its index expressions and its
// value, the last (an expression libclang exposes so, such as `__builtin_choose_expr`, is taken for
// one too: `syntactic_leaves` takes it and its last operand alike)
def private is_designation(n : FoldNode) : bool => n.kind == "UnexposedExpr" && !is_fold_wrapper(n) && !empty(n.kids)

// the items under semantic initializer list `js` that are no list, into `items`
def private semantic_leaves(js : JsonValue?; var items : array<JsonValue?>) {
    for (entry in list_entries(js)) {
        if (node_kind(entry) == "InitListExpr") {
            semantic_leaves(entry, items)
        } else {
            items |> push(entry)
        }
    }
}

// fold node `c`'s fold given to dump node `js`, where it has one
def private give_fold(var d : Dumper; js : JsonValue?; c : FoldNode) {
    if (c.folded && !empty(c.tag)) {
        d.node_folds[unsafe(reinterpret<uint64>(js))] = PairedFold(tag = c.tag, value = c.value)
    }
}

// the integer nodes whose value das computes and clang's fold may give another
let private INTEGER_ARITHMETIC <- ["un", "bin", "cast", "cond"]

// whether node `x` and its operands are integers, which no rounding mode reaches
def private computes_in_integers(d : Dumper; x : CirExpr?) : bool => is_integer_node(d, x) && is_integer_node(d, x.a) && is_integer_node(d, x.b) && is_integer_node(d, x.c)

// whether node `x` is present and of a floating type (`needs_fold`)
def private is_floating_node(d : Dumper; x : CirExpr?) : bool => x != null && d.tu.types[x.t].k == "float"

// whether node `x` is absent or of an integer type (`computes_in_integers`)
def private is_integer_node(d : Dumper; x : CirExpr?) : bool => x == null || d.tu.types[x.t].k == "int"

// node `x` of a static initializer, recorded as holding `v` for the nodes enclosing it
// (`default_value`)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#integer-folds")]
def private held_value(var d : Dumper; var x : CirExpr?; v : ContextValue) : CirExpr? {
    d.static_values[unsafe(reinterpret<uint64>(x))] = v
    return x
}

let VA_ARG = "__builtin_va_arg"
let EXPECT = "__builtin_expect"
let EXPECT_WITH_PROBABILITY = "__builtin_expect_with_probability"

// clang's value of integer expression cursor `c` in a constant context, the one Sema folds a case
// label in (`EvaluateKnownConstInt`)
def private context_int(var c : CXCursor; var v : int64&) : bool {
    var x : ContextValue
    let folded = context_value(c, x, false) && x.k == CV_INT
    v = x.i
    return folded
}

// clang's value of expression cursor `c` in a constant context (`context_int`): the evaluator's
// fold where it gives one; where it gives none only a `__builtin_constant_p` that folds in no
// other context can be the cause, which a constant context answers 1 when its argument folds there
// to a number, the null pointer's offsets or a string's, and 0 otherwise (ExprConstant's
// `EvaluateBuiltinConstantP`), and each operator above it is computed in its own type. `strict` is
// that argument's fold, where a comma's left operand must fold too: the evaluator alone takes
// `(v, 3)` as 3, which the builtin answers 0
[arch(at="ARCHITECTURE_DUMPER.md#builtin-constant-p")]
def private context_value(var c : CXCursor; var x : ContextValue&; strict : bool) : bool {
    let comma = string(clang_getCursorSpelling(c)) == "," || holds_comma(c)
    if ((!strict || !comma) && evaluated_value(c, x)) {
        return true
    }
    var kids <- expr_kids(c)
    let kind = clang_getCursorKind(c)
    var t = clang_getCursorType(c)
    var a, b : ContextValue
    if (kind == CXCursorKind.CallExpr) {
        return context_call(c, kids, x, strict)
    }
    if (kind == CXCursorKind.ConditionalOperator) {
        if (length(kids) != 3 || !context_value(kids[0], a, strict)) {
            return false
        }
        let taken = a.k == CV_FLOAT ? a.f != 0.0lf : a.k == CV_STRING || a.i != 0l
        var arm = taken ? kids[1] : kids[2]
        return context_value(arm, b, strict) && converted_value(t, clang_getCursorType(arm), b, x)
    }
    let op = kind == CXCursorKind.UnaryOperator ? clang_getCursorUnaryOperatorKind(c) : CXUnaryOperatorKind.CXUnaryOperator_Invalid
    if (op != CXUnaryOperatorKind.CXUnaryOperator_Invalid) {
        if (length(kids) != 1 || !context_value(kids[0], a, strict) || a.k == CV_STRING) {
            return false
        }
        if (op == CXUnaryOperatorKind.CXUnaryOperator_LNot) {
            x = ContextValue(k = CV_INT, i = (a.k == CV_FLOAT ? a.f == 0.0lf : a.i == 0l) ? 1l : 0l)
            return true
        }
        let known = op == CXUnaryOperatorKind.CXUnaryOperator_Minus || op == CXUnaryOperatorKind.CXUnaryOperator_Plus || op == CXUnaryOperatorKind.CXUnaryOperator_Extension || (op == CXUnaryOperatorKind.CXUnaryOperator_Not && a.k == CV_INT)
        let minus = op == CXUnaryOperatorKind.CXUnaryOperator_Minus
        let r = a.k == CV_FLOAT ? ContextValue(k = CV_FLOAT, f = minus ? -a.f : a.f) : ContextValue(k = CV_INT, i = minus ? int64(0ul - uint64(a.i)) : op == CXUnaryOperatorKind.CXUnaryOperator_Not ? ~a.i : a.i)
        return known && converted_value(t, t, r, x)
    }
    if (kind == CXCursorKind.BinaryOperator && length(kids) == 2) {
        return context_binary(c, kids[0], kids[1], x, strict)
    }
    // parentheses, a cast, and a node spanning its one operand's text, which is an implicit cast
    // or a constant expression's wrapper (libclang gives it its operand's kind): the operand
    // converted to the type. Any other node (an `offsetof`, a builtin call) is no fold here
    let wraps = length(kids) == 1 && (kind == CXCursorKind.ParenExpr || kind == CXCursorKind.CStyleCastExpr || clang_equalRanges(clang_getCursorExtent(c), clang_getCursorExtent(kids[0])) != 0u)
    return wraps && context_value(kids[0], a, strict) && converted_value(t, clang_getCursorType(kids[0]), a, x)
}

// clang's answer of `__builtin_constant_p` over an argument folding to `a` in a constant context:
// 1 for a number, a null-based address and the first character of a string literal, 0 for any
// other address into a string (ExprConstant's `EvaluateBuiltinConstantPForLValue`)
def private constant_p_of(folded : bool; a : ContextValue) : int => folded && (a.k != CV_STRING || a.i == 0l) ? 1 : 0

// `context_value` of call `c` with expression children `kids` (the callee first): a
// `__builtin_constant_p`'s answer, `__builtin_expect`'s first argument, the hint aside
def private context_call(var c : CXCursor; var kids : array<CXCursor>; var x : ContextValue&; strict : bool) : bool {
    var a : ContextValue
    var t = clang_getCursorType(c)
    if (calls_builtin(c, EXPECT) || calls_builtin(c, EXPECT_WITH_PROBABILITY)) {
        return length(kids) >= 3 && context_value(kids[1], a, strict) && converted_value(t, clang_getCursorType(kids[1]), a, x)
    }
    if (!calls_constant_p(c) || length(kids) != 2) {
        return false
    }
    let folded = context_value(kids[1], a, true)
    x = ContextValue(k = CV_INT, i = int64(constant_p_of(folded, a)))
    return true
}

// `context_value` of binary operator `c` over operands `l` and `r`, which clang has converted to
// the common type its operator computes in (a shift's to their own, pointer arithmetic's offset
// to an integer)
def private context_binary(var c : CXCursor; var l : CXCursor; var r : CXCursor; var x : ContextValue&; strict : bool) : bool {
    let op = clang_getCursorBinaryOperatorKind(c)
    var a, b : ContextValue
    if (!context_value(l, a, strict)) {
        return false
    }
    let logical = op == CXBinaryOperatorKind.CXBinaryOperator_LAnd || op == CXBinaryOperatorKind.CXBinaryOperator_LOr
    let a_true = a.k == CV_FLOAT ? a.f != 0.0lf : a.k == CV_STRING || a.i != 0l
    if (logical && (op == CXBinaryOperatorKind.CXBinaryOperator_LAnd) != a_true) {
        x = ContextValue(k = CV_INT, i = a_true ? 1l : 0l)
        return true
    }
    if (!context_value(r, b, strict)) {
        return false
    }
    if (op == CXBinaryOperatorKind.CXBinaryOperator_Comma) {
        x = b
        return true
    }
    if (logical) {
        x = ContextValue(k = CV_INT, i = (b.k == CV_FLOAT ? b.f != 0.0lf : b.k == CV_STRING || b.i != 0l) ? 1l : 0l)
        return true
    }
    var t = clang_getCursorType(c)
    var lt = clang_getCursorType(l)
    var rt = clang_getCursorType(r)
    let l_ptr = clang_getCanonicalType(lt).kind == CXTypeKind.Pointer
    let r_ptr = clang_getCanonicalType(rt).kind == CXTypeKind.Pointer
    let additive = op == CXBinaryOperatorKind.CXBinaryOperator_Add || op == CXBinaryOperatorKind.CXBinaryOperator_Sub
    if (additive && (l_ptr || r_ptr)) {
        return pointer_arith(op == CXBinaryOperatorKind.CXBinaryOperator_Sub, l_ptr, r_ptr, lt, rt, a, b, x)
    }
    if (a.k == CV_STRING || b.k == CV_STRING) {
        return false
    }
    if (a.k == CV_FLOAT || b.k == CV_FLOAT) {
        return a.k == b.k && float_binary(op, t, a.f, b.f, x)
    }
    return int_binary(op, t, lt, a.i, b.i, x)
}

// integer operator `op` of type `t` over `ai` and `bi`, which hold the left operand's type `lt`
// (a comparison's common type)
def private int_binary(op : CXBinaryOperatorKind; var t : CXType; var lt : CXType; ai : int64; bi : int64; var x : ContextValue&) : bool {
    var w = 0
    var is_signed = false
    if (!int_shape(lt, w, is_signed)) {
        return false
    }
    let u64 = !is_signed && w >= 64
    if (is_comparison(op)) {
        let less = u64 ? uint64(ai) < uint64(bi) : ai < bi
        let greater = u64 ? uint64(ai) > uint64(bi) : ai > bi
        x = ContextValue(k = CV_INT, i = compared(op, less, greater, ai == bi) ? 1l : 0l)
        return true
    }
    var raw = 0l
    if (op == CXBinaryOperatorKind.CXBinaryOperator_Add || op == CXBinaryOperatorKind.CXBinaryOperator_Sub || op == CXBinaryOperatorKind.CXBinaryOperator_Mul) {
        // in `uint64`, where an overflow wraps
        let ua = uint64(ai)
        let ub = uint64(bi)
        raw = int64(op == CXBinaryOperatorKind.CXBinaryOperator_Add ? ua + ub : op == CXBinaryOperatorKind.CXBinaryOperator_Sub ? ua - ub : ua * ub)
    } elif (op == CXBinaryOperatorKind.CXBinaryOperator_Div || op == CXBinaryOperatorKind.CXBinaryOperator_Rem) {
        if (!int_divide(op == CXBinaryOperatorKind.CXBinaryOperator_Div, u64, ai, bi, raw)) {
            return false
        }
    } elif (op == CXBinaryOperatorKind.CXBinaryOperator_And || op == CXBinaryOperatorKind.CXBinaryOperator_Or || op == CXBinaryOperatorKind.CXBinaryOperator_Xor) {
        raw = op == CXBinaryOperatorKind.CXBinaryOperator_And ? ai & bi : op == CXBinaryOperatorKind.CXBinaryOperator_Or ? ai | bi : ai ^ bi
    } elif (op == CXBinaryOperatorKind.CXBinaryOperator_Shl || op == CXBinaryOperatorKind.CXBinaryOperator_Shr) {
        // a count past the left operand's width is no constant either
        if (bi < 0l || bi >= int64(w)) {
            return false
        }
        raw = op == CXBinaryOperatorKind.CXBinaryOperator_Shl ? int64(uint64(ai) << uint64(bi)) : u64 ? int64(uint64(ai) >> uint64(bi)) : ai >> bi
    } else {
        return false
    }
    return converted_value(t, t, ContextValue(k = CV_INT, i = raw), x)
}

// `ai / bi` (`div`) or `ai % bi` into `raw`, in `uint64` where `u64`: a zero divisor and the one
// quotient past the type are no constant
def private int_divide(div : bool; u64 : bool; ai : int64; bi : int64; var raw : int64&) : bool {
    if (bi == 0l || (!u64 && ai == LONG_MIN && bi == -1l)) {
        return false
    }
    raw = u64 ? int64(div ? uint64(ai) / uint64(bi) : uint64(ai) % uint64(bi)) : (div ? ai / bi : ai % bi)
    return true
}

// `p + n`, `n + p`, `p - n` and `p - q` over values `a` and `b` of pointer and integer types `lt`
// and `rt`: an offset counts the pointee's size, and a difference of two null-based addresses
// counts it back
def private pointer_arith(sub : bool; l_ptr : bool; r_ptr : bool; var lt : CXType; var rt : CXType; a : ContextValue; b : ContextValue; var x : ContextValue&) : bool {
    let size = clang_Type_getSizeOf(clang_getPointeeType(clang_getCanonicalType(l_ptr ? lt : rt)))
    if (size <= 0l) {
        return false
    }
    if (l_ptr && r_ptr) {
        let diff = int64(uint64(a.i) - uint64(b.i))
        x = ContextValue(k = CV_INT, i = diff / size)
        return sub && a.k == CV_INT && b.k == CV_INT && diff % size == 0l
    }
    let base = l_ptr ? a : b
    let n = l_ptr ? b.i : a.i
    x = ContextValue(k = base.k, i = int64(uint64(base.i) + uint64((sub ? -n : n) * size)))
    return (l_ptr || !sub) && (l_ptr ? b.k : a.k) == CV_INT
}

def private is_comparison(op : CXBinaryOperatorKind) : bool =>
    op == CXBinaryOperatorKind.CXBinaryOperator_LT || op == CXBinaryOperatorKind.CXBinaryOperator_GT || op == CXBinaryOperatorKind.CXBinaryOperator_LE || op == CXBinaryOperatorKind.CXBinaryOperator_GE || op == CXBinaryOperatorKind.CXBinaryOperator_EQ || op == CXBinaryOperatorKind.CXBinaryOperator_NE

// comparison `op` given how its operands order (a NaN orders neither way and equals nothing)
def private compared(op : CXBinaryOperatorKind; less : bool; greater : bool; same : bool) : bool {
    if (op == CXBinaryOperatorKind.CXBinaryOperator_LT || op == CXBinaryOperatorKind.CXBinaryOperator_GT) {
        return op == CXBinaryOperatorKind.CXBinaryOperator_LT ? less : greater
    }
    if (op == CXBinaryOperatorKind.CXBinaryOperator_LE || op == CXBinaryOperatorKind.CXBinaryOperator_GE) {
        return op == CXBinaryOperatorKind.CXBinaryOperator_LE ? less || same : greater || same
    }
    return op == CXBinaryOperatorKind.CXBinaryOperator_EQ ? same : !same
}

// a floating operator over `a` and `b`, the result held in type `t`: arithmetic in `t`, a
// comparison an `int`
def private float_binary(op : CXBinaryOperatorKind; var t : CXType; a : double; b : double; var x : ContextValue&) : bool {
    var f = 0.0lf
    if (op == CXBinaryOperatorKind.CXBinaryOperator_Add) {
        f = a + b
    } elif (op == CXBinaryOperatorKind.CXBinaryOperator_Sub) {
        f = a - b
    } elif (op == CXBinaryOperatorKind.CXBinaryOperator_Mul) {
        f = a * b
    } elif (op == CXBinaryOperatorKind.CXBinaryOperator_Div && b != 0.0lf) {
        f = a / b
    } else {
        x = ContextValue(k = CV_INT, i = compared(op, a < b, a > b, a == b) ? 1l : 0l)
        return is_comparison(op)
    }
    return converted_value(t, t, ContextValue(k = CV_FLOAT, f = f), x)
}

// clang's value of each end of every case label of function definition `c`, whatever file the
// label's text lives in, by its site (the function's name and the key of the label's first token)
// and its ordinal among the site's labels in tree order, which the dump's walk numbers alike
// (`number_cases`): a macro expanded in a macro and a file included twice spell labels at one site
// that clang values apart. libclang also walks the expressions of a type a declaration, a cast, a
// compound literal or a `sizeof` spells (a `typeof`'s operand), which the dump writes only for a
// typedef: a label there is left unnumbered (`in_type_operand`), and a site's count is kept to
// check the two walks by
def private register_case_values(var d : Dumper; var c : CXCursor) {
    walk_case_values(d, c, string(clang_getCursorSpelling(c)))
}

def private walk_case_values(var d : Dumper; var c : CXCursor; fn : string) {
    clang_visitChildren(c) $(var kid, _parent) {
        if (in_type_operand(d, c, kid)) {
            return CXChildVisitResult.Continue
        }
        if (clang_getCursorKind(kid) == CXCursorKind.CaseStmt && d.refold_pass == REFOLD_NONE) {
            let site = "{fn}#{extent_key(d, kid)}"
            let ordinal = d.case_counts?[site] ?? 0
            d.case_counts[site] = ordinal + 1
            d.fn_cases[fn] |> push("{site}#{ordinal}")
            register_case_value(d, kid, "{site}#{ordinal}")
        } elif (clang_getCursorKind(kid) == CXCursorKind.CaseStmt) {
            let met = d.refold_met?[fn] ?? 0
            d.refold_met[fn] = met + 1
            let ordinal = refold_ordinal(d, fn, met)
            if (key_exists(d.case_refolds, ordinal)) {
                register_case_value(d, kid, ordinal)
            }
        }
        walk_case_values(d, kid, fn)
        return CXChildVisitResult.Continue
    }
}

// whether expression `kid` of cursor `parent` is an expression of a type the parent spells, which
// clang's JSON leaves out: any expression of a variable's, a parameter's, a field's or a function's
// declaration but a variable's initializer; any of a cast's or a compound literal's but the last,
// its operand or its initializer list; a `sizeof`'s or an `_Alignof`'s that ends before the
// operator does (`sizeof(typeof(e))`, where `sizeof (e)` ends with it); a `va_arg`'s type. libclang
// walks no type of a `_Generic` association, nor a typedef's, which the JSON writes
def private in_type_operand(var d : Dumper; var parent : CXCursor; var kid : CXCursor) : bool {
    if (clang_isExpression(clang_getCursorKind(kid)) == 0u) {
        return false
    }
    let kind = clang_getCursorKind(parent)
    if (kind == CXCursorKind.VarDecl || kind == CXCursorKind.ParmDecl || kind == CXCursorKind.FieldDecl || kind == CXCursorKind.FunctionDecl) {
        return kind != CXCursorKind.VarDecl || clang_equalCursors(kid, clang_Cursor_getVarDeclInitializer(parent)) == 0u
    }
    if (kind == CXCursorKind.CStyleCastExpr || kind == CXCursorKind.CompoundLiteralExpr) {
        var kids <- expr_kids(parent)
        return clang_equalCursors(kid, kids[length(kids) - 1]) == 0u
    }
    if (kind == CXCursorKind.UnaryExpr) {
        return extent_edge(kid, true) < extent_edge(parent, true)
    }
    if (kind == CXCursorKind.UnexposedExpr && spells_word(parent, VA_ARG, d.va_arg_texts, d.clang_names)) {
        // libclang visits the type before the list, which the source spells first
        var kids <- expr_kids(parent)
        if (length(kids) != 2) {
            return false
        }
        var other = clang_equalCursors(kids[0], kid) != 0u ? kids[1] : kids[0]
        return extent_edge(kid, false) > extent_edge(other, false)
    }
    return false
}

// the offset where cursor `c`'s extent begins, or one past its last character (`end`)
def private extent_edge(var c : CXCursor; end : bool) : uint {
    var file : CXFile
    var line, column, offset : uint
    var extent = clang_getCursorExtent(c)
    clang_getSpellingLocation(end ? clang_getRangeEnd(extent) : clang_getRangeStart(extent), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
    return offset
}

// clang's condition folds of function definition `c` under a directed rounding, in a unit whose
// main file or an included program file spells `FENV_ROUND`: each full
// expression's tree with the values clang's -O0 build writes at its fold places
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#condition-folds")]
def private register_condition_folds(var d : Dumper; var c : CXCursor) {
    if (d.condition_gate) {
        d.condition_eager = clang_getCursorLinkage(c) != CXLinkageKind.Internal
        walk_full_expressions(d, c, string(clang_getCursorSpelling(c)))
    }
}

// variable declaration `c` the walk meets, noted where it holds an initializer
def private note_initialized_var(var d : Dumper; var c : CXCursor) {
    if (clang_Cursor_isNull(clang_Cursor_getVarDeclInitializer(c)) == 0) {
        d.initialized_vars[cursor_key(d, c)] |> push(c)
    }
}

// whether expression `c` reads a file-scope variable whose definition with its initializer the walk
// has not met: one after the function being registered
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#condition-folds")]
def private reads_later_definition(var d : Dumper; var c : CXCursor) : bool {
    return false if (clang_getCursorKind(c) != CXCursorKind.DeclRefExpr)
    var ref = clang_getCursorReferenced(c)
    return false if (clang_getCursorKind(ref) != CXCursorKind.VarDecl)
    var initialized = clang_getCursorDefinition(ref)
    return false if (clang_Cursor_isNull(initialized) != 0 || clang_getCursorKind(clang_getCursorSemanticParent(initialized)) != CXCursorKind.TranslationUnit)
    let key = cursor_key(d, initialized)
    if (key_exists(d.initialized_vars, key)) {
        for (met in d.initialized_vars[key]) {
            var other = met
            return false if (clang_equalCursors(other, initialized) != 0u)
        }
    }
    return true
}

// the full expressions under cursor `c` of function `fn` (`register_full_expression`): an
// expression of a statement but a `case` label's or an asm statement's, an automatic variable's
// initializer; a statement expression's statements hold theirs, a type's expressions none
def private walk_full_expressions(var d : Dumper; var c : CXCursor; fn : string) {
    let kind = clang_getCursorKind(c)
    var kids : array<CXCursor>
    clang_visitChildren(c) $(var kid, _parent) {
        kids |> push(kid)
        return CXChildVisitResult.Continue
    }
    let statement = clang_isStatement(kind) != 0u && kind != CXCursorKind.AsmStmt
    var no_arms : array<CXCursor>
    for (i in range(length(kids))) {
        let k = clang_getCursorKind(kids[i])
        if (in_type_operand(d, c, kids[i])) {
            continue
        } elif (clang_isExpression(k) != 0u) {
            if (statement && (kind != CXCursorKind.CaseStmt || i == length(kids) - 1)) {
                register_full_expression(d, kids[i], fn, kind == CXCursorKind.IfStmt && i == 0 ? kids : no_arms)
            }
            walk_full_expressions(d, kids[i], fn)
        } elif (k == CXCursorKind.VarDecl && clang_Cursor_hasVarDeclGlobalStorage(kids[i]) == 0 && clang_Cursor_hasVarDeclExternalStorage(kids[i]) == 0 && clang_Cursor_isNull(clang_Cursor_getVarDeclInitializer(kids[i])) == 0) {
            var inscope init <- expr_kids(kids[i])
            register_full_expression(d, init.back(), fn, no_arms)
            walk_full_expressions(d, init.back(), fn)
        } elif (clang_isStatement(k) != 0u) {
            walk_full_expressions(d, kids[i], fn)
        }
    }
}

// full expression `root` of function `fn` recorded by its first token and its index among the
// function's full expressions there, where a node of it folds: an `if` condition (`arms`, the
// statement's children) whole unless the arm it drops holds a label, else as a branch; any other
// as a value (`decide_conditions`)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#condition-folds")]
def private register_full_expression(var d : Dumper; var root : CXCursor; fn : string; var arms : array<CXCursor>) {
    let site = "{fn}#{extent_key(d, root)}"
    let ordinal = d.condition_counts?[site] ?? 0
    d.condition_counts[site] = ordinal + 1
    var nodes : array<CondNode>
    var cursors : array<CXCursor>
    record_condition_node(root, nodes, cursors)
    note_list_items(d, nodes, cursors)
    var late = false
    for (n, c in nodes, cursors) {
        n.late = reads_later_definition(d, c)
        late = late || n.late
    }
    let key = "{site}#{ordinal}"
    if (late && !d.condition_eager) {
        // a function of internal linkage clang generates at its definition where a `used` attribute
        // reaches it (`join_condition_folds`), else at the unit's end
        var used := nodes
        decide_tree(used, cursors, arms)
        d.condition_used_trees[key] <- used
        for (n in nodes) {
            n.late = false
        }
    }
    decide_tree(nodes, cursors, arms)
    if (holds_folds(nodes, 0)) {
        d.condition_trees[key] <- nodes
        d.condition_sites[fn] |> push(key)
    }
}

// the values of full expression tree `nodes` (`register_full_expression`)
def private decide_tree(var nodes : array<CondNode>; var cursors : array<CXCursor>; var arms : array<CXCursor>) {
    var v = 0l
    if (empty(arms)) {
        decide_conditions(nodes, cursors, 0, false)
    } elif (condition_value(nodes, cursors, 0, v) && (v != 0l ? length(arms) < 3 || !holds_label(arms[2]) : !holds_label(arms[1]))) {
        nodes[0].folds = true
        nodes[0].value = v
    } else {
        decide_conditions(nodes, cursors, 0, true)
    }
}

// cursor `c` and the expressions under it appended to `nodes` in preorder, the cursors to
// `cursors`; a cast's or a compound literal's type expressions are left out; its index
def private record_condition_node(var c : CXCursor; var nodes : array<CondNode>; var cursors : array<CXCursor>) : int {
    let at = length(nodes)
    let kind = clang_getCursorKind(c)
    let binary = kind == CXCursorKind.BinaryOperator || kind == CXCursorKind.CompoundAssignOperator
    let unary = kind == CXCursorKind.UnaryOperator ? clang_getCursorUnaryOperatorKind(c) : CXUnaryOperatorKind.CXUnaryOperator_Invalid
    nodes |> emplace(CondNode(kind = string(clang_getCursorKindSpelling(kind)), op = binary ? string(clang_getCursorSpelling(c)) : "", lnot = unary == CXUnaryOperatorKind.CXUnaryOperator_LNot, extension = unary == CXUnaryOperatorKind.CXUnaryOperator_Extension))
    cursors |> push(c)
    var kids : array<int>
    var others = 0
    clang_visitChildren(c) $(var kid, _parent) {
        if (clang_isExpression(clang_getCursorKind(kid)) != 0u) {
            kids |> push(record_condition_node(kid, nodes, cursors))
        } else {
            others++
        }
        return CXChildVisitResult.Continue
    }
    if ((kind == CXCursorKind.CStyleCastExpr || kind == CXCursorKind.CompoundLiteralExpr) && length(kids) > 1) {
        others += length(kids) - 1
        kids |> erase(0, length(kids) - 1)
    }
    nodes[at].kids <- kids
    nodes[at].others = others
    return at
}

// the first token of each condition node of `nodes`, by which the dump's semantic initializer list,
// in its own order, holds a syntactic list item's value (`list_item_value`)
def private note_list_items(var d : Dumper; var nodes : array<CondNode>; var cursors : array<CXCursor>) {
    for (n, c in nodes, cursors) {
        n.at = extent_key(d, c)
    }
}

// the value of initializer list item `k`: a designated item's last expression, libclang exposing
// the designation as an `UnexposedExpr` over its index expressions and the value
def private list_item_value(nodes : array<CondNode>; k : int) : int => nodes[k].kind == "UnexposedExpr" && !is_condition_wrapper(nodes[k]) && !empty(nodes[k].kids) ? nodes[k].kids.back() : k

// the entries of the dump's initializer list `js` (`list_entries`) whose first token is `at`, in the
// list's order into `found`, a list a brace elision leaves implicit (`elided_list`) searched through
// unless `list` asks for a list; a macro spelling several items gives them one first token
def private dump_list_items(var d : Dumper; js : JsonValue?; at : string; list : bool; var found : array<JsonValue?>) {
    for (kid in list_entries(js)) {
        let k = node_kind(kid)
        if (k != "ImplicitValueInitExpr" && begin_key(d, kid) == at && (k == "InitListExpr") == list) {
            found |> push(kid)
        } elif (k == "InitListExpr" && !list && elided_list(d, kid)) {
            dump_list_items(d, kid, at, list, found)
        }
    }
}

// whether the dump's initializer list `js` is one a brace elision leaves implicit: it begins at an
// entry's first token, where a list in braces begins at its brace
def private elided_list(var d : Dumper; js : JsonValue?) : bool {
    let begin = begin_key(d, js)
    for (kid in list_entries(js)) {
        if (node_kind(kid) != "ImplicitValueInitExpr" && begin_key(d, kid) == begin) {
            return true
        }
    }
    return false
}

// whether condition node `n` is an implicit conversion libclang exposes as an `UnexposedExpr`
def private is_condition_wrapper(n : CondNode) : bool => n.kind == "UnexposedExpr" && length(n.kids) == 1 && n.others == 0

// node `n` below its parentheses, implicit conversions and `__extension__`
def private condition_operand(nodes : array<CondNode>; n : int) : int {
    var m = n
    while (length(nodes[m].kids) == 1 && (nodes[m].kind == "ParenExpr" || nodes[m].extension || is_condition_wrapper(nodes[m]))) {
        m = nodes[m].kids[0]
    }
    return m
}

// the values of the nodes under condition node `n` (`register_full_expression`), as clang's -O0
// build folds them: a value's `?:` condition and `&&` or `||` left operand; in a branch (`branch`)
// the `&&` or `||` left operand folding to the operator's identity, a `!` operand's and a `?:`
// condition's branches
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#condition-folds")]
def private decide_conditions(var nodes : array<CondNode>; var cursors : array<CXCursor>; n : int; branch : bool) {
    let m = condition_operand(nodes, n)
    let kind = nodes[m].kind
    let op = nodes[m].op
    let lnot = nodes[m].lnot
    let kids := nodes[m].kids
    var v = 0l
    if (kind == "BinaryOperator" && (op == "&&" || op == "||") && length(kids) == 2) {
        if (condition_value(nodes, cursors, kids[0], v) && (!branch || (v != 0l) == (op == "&&"))) {
            nodes[kids[0]].folds = true
            nodes[kids[0]].value = v
        } else {
            decide_conditions(nodes, cursors, kids[0], true)
        }
        decide_conditions(nodes, cursors, kids[1], branch)
    } elif (kind == "ConditionalOperator" && length(kids) == 3) {
        if (!branch && condition_value(nodes, cursors, kids[0], v)) {
            nodes[kids[0]].folds = true
            nodes[kids[0]].value = v
        } else {
            decide_conditions(nodes, cursors, kids[0], true)
        }
        decide_conditions(nodes, cursors, kids[1], branch)
        decide_conditions(nodes, cursors, kids[2], branch)
    } elif (branch && lnot && length(kids) == 1) {
        decide_conditions(nodes, cursors, kids[0], true)
    } else {
        for (k in kids) {
            decide_conditions(nodes, cursors, k, false)
        }
    }
}

// clang's -O0 build's value of condition node `n` into `v`: one holding a floating operation that
// clang's evaluator folds to an integer, with no side effect, no operation C leaves undefined and no
// read of a variable initialized after the function
def private condition_value(nodes : array<CondNode>; var cursors : array<CXCursor>; n : int; var v : int64&) : bool => holds_floating_operation(nodes, cursors, n) && evaluated_int(cursors[n], v) && !evaluated_effect(cursors[n]) && defined_operations(nodes, cursors, n) && !reads_late(nodes, n)

// whether a node under condition node `n` reads a variable initialized after the function
def private reads_late(nodes : array<CondNode>; n : int) : bool {
    return true if (nodes[n].late)
    for (k in nodes[n].kids) {
        return true if (reads_late(nodes, k))
    }
    return false
}

// whether condition node `n` holds a floating node but a lone literal, or a conversion of one
def private holds_floating_operation(nodes : array<CondNode>; var cursors : array<CXCursor>; n : int) : bool {
    let kids & = unsafe(nodes[n].kids)
    if (nodes[n].kind == "FloatingLiteral" || (nodes[n].kind == "ParenExpr" && length(kids) == 1)) {
        return nodes[n].kind == "ParenExpr" && holds_floating_operation(nodes, cursors, kids[0])
    }
    var t = clang_getCursorType(cursors[n])
    if (is_floating(t) || ((nodes[n].kind == "CStyleCastExpr" || is_condition_wrapper(nodes[n])) && !empty(kids) && is_floating(clang_getCursorType(cursors[kids.back()])))) {
        return true
    }
    for (k in kids) {
        if (holds_floating_operation(nodes, cursors, k)) {
            return true
        }
    }
    return false
}

// whether no operation under condition node `n` is one C leaves undefined and clang's evaluator
// gives a value, which code generation computes at run time: a signed `+`, `-` or `*` past its type,
// a signed unary `-`, `/` or `%` of the type's minimum (by -1), a shift `undefined_shift` names, a
// conversion of a floating value outside its integer type
def private defined_operations(nodes : array<CondNode>; var cursors : array<CXCursor>; n : int) : bool {
    let kids & = unsafe(nodes[n].kids)
    var t = clang_getCursorType(cursors[n])
    var w = 0
    var is_signed = false
    var a, b : int64
    if ((nodes[n].kind == "CStyleCastExpr" || is_condition_wrapper(nodes[n])) && !empty(kids) && starts_with(fold_tag(t), "i")) {
        var from = clang_getCursorType(cursors[kids.back()])
        var x : ContextValue
        if (is_floating(from) && evaluated_value(cursors[kids.back()], x) && x.k == CV_FLOAT && !defined_conversion(t, x)) {
            return false
        }
    } elif (nodes[n].kind == "UnaryOperator" && length(kids) == 1 && clang_getCursorUnaryOperatorKind(cursors[n]) == CXUnaryOperatorKind.CXUnaryOperator_Minus && int_shape(t, w, is_signed) && is_signed && w <= 64) {
        if (evaluated_int(cursors[kids[0]], a) && a == signed_minimum(w)) {
            return false
        }
    } elif (nodes[n].kind == "BinaryOperator" && GUARDED_OPERATORS |> has_value(nodes[n].op) && length(kids) == 2 && int_shape(t, w, is_signed) && w <= 64 && evaluated_int(cursors[kids[0]], a) && evaluated_int(cursors[kids[1]], b)) {
        let op = nodes[n].op
        if ((is_signed && (op == "+" || op == "-" || op == "*") && signed_overflow(op, a, b, w)) || (is_signed && (op == "/" || op == "%") && b == -1l && a == signed_minimum(w)) || ((op == "<<" || op == ">>") && undefined_shift(op, a, b, w, is_signed))) {
            return false
        }
    }
    for (k in kids) {
        if (!defined_operations(nodes, cursors, k)) {
            return false
        }
    }
    return true
}

// whether `a op b` of signed `w`-bit operands lies outside the type
def private signed_overflow(op : string; a, b : int64; w : int) : bool {
    if (w < 64) {
        let r = op == "+" ? a + b : op == "-" ? a - b : a * b
        let top = (1l << int64(w - 1)) - 1l
        return r > top || r < -top - 1l
    }
    let most = 9223372036854775807l
    let least = -most - 1l
    if (op == "+") {
        return (b > 0l && a > most - b) || (b < 0l && a < least - b)
    } elif (op == "-") {
        return (b < 0l && a > most + b) || (b > 0l && a < least + b)
    }
    return a != 0l && b != 0l && ((a == -1l && b == least) || (b == -1l && a == least) || (a * b) / b != a)
}

// the binary operators whose operand values can make an integer result undefined (`defined_operations`)
let private GUARDED_OPERATORS <- ["+", "-", "*", "/", "%", "<<", ">>"]

// the minimum of a signed `w`-bit type
def private signed_minimum(w : int) : int64 => w < 64 ? -(1l << int64(w - 1)) : -9223372036854775807l - 1l

// whether shift `a op b` of a `w`-bit left operand (`is_signed`) is one clang's evaluator notes as
// undefined: a count below zero or past the width, a signed `<<` of a negative value or one shifting a
// set bit past the sign bit
def private undefined_shift(op : string; a, b : int64; w : int; is_signed : bool) : bool {
    if (b < 0l || b >= int64(w)) {
        return true
    }
    return op == "<<" && is_signed && (a < 0l || (b > 0l && (uint64(a) >> uint64(int64(w) - b)) != 0ul))
}

// whether statement cursor `c` holds a label, a `case` or `default` label included
def private holds_label(var c : CXCursor) : bool {
    let kind = clang_getCursorKind(c)
    if (kind == CXCursorKind.LabelStmt || kind == CXCursorKind.CaseStmt || kind == CXCursorKind.DefaultStmt) {
        return true
    }
    var found = false
    clang_visitChildren(c) $(var kid, _parent) {
        found = holds_label(kid)
        return found ? CXChildVisitResult.Break : CXChildVisitResult.Continue
    }
    return found
}

// whether condition node `n` or a node under it has a value
def private holds_folds(nodes : array<CondNode>; n : int) : bool {
    if (nodes[n].folds) {
        return true
    }
    for (k in nodes[n].kids) {
        if (holds_folds(nodes, k)) {
            return true
        }
    }
    return false
}

// clang's value of each end of case label `c` (a GNU range's children are its two ends and its
// statement, a plain label's its value and its statement), registered only where clang folds
// every end: the dump's JSON writes no value for a label, and clang's value is the one its
// cast narrows and a GNU-folded overflow wraps. A plain label's source is the operand of its
// conversion to the controlling type, a node spanning the label's text, else the label itself
def private register_case_value(var d : Dumper; var c : CXCursor; ordinal : string) {
    var kids : array<CXCursor>
    clang_visitChildren(c) $(var kid, _parent) {
        kids |> push(kid)
        return CXChildVisitResult.Continue
    }
    if (d.refold_pass == REFOLD_NOTE) {
        note_case_calls(d, kids)
        return
    }
    var value : CaseValue
    if (!context_int(kids[0], value.lo) || (length(kids) == 3 && !context_int(kids[1], value.hi))) {
        if (d.refold_pass == REFOLD_NONE && (holds_constant_p(kids[0]) || (length(kids) == 3 && holds_constant_p(kids[1])))) {
            d.case_refolds |> insert(ordinal)
        }
        return
    }
    if (length(kids) == 2) {
        value.hi = value.lo
        value.source = value.lo
        var inner <- expr_kids(kids[0])
        var source = length(inner) == 1 && clang_equalRanges(clang_getCursorExtent(kids[0]), clang_getCursorExtent(inner[0])) != 0u ? inner[0] : kids[0]
        var w = 0
        var is_signed = false
        value.source_signed = int_shape(clang_getCursorType(source), w, is_signed) && is_signed && context_int(source, value.source)
    }
    d.case_values[ordinal] = value
}

// the ordinal the unit's walk gave the `met`-th label of function `fn`, "" past its labels
def private refold_ordinal(var d : Dumper; fn : string; met : int) : string {
    var ordinal = ""
    get(d.fn_cases, fn) $(labels) {
        if (met < length(labels)) {
            ordinal = labels[met]
        }
    }
    return ordinal
}

// the `__builtin_constant_p` calls of case label `ordinal`'s ends (`kids`, its statement last) in
// the preprocessed text, each outermost call with its answer, a call under it being its argument's
[arch(at="ARCHITECTURE_DUMPER.md#builtin-constant-p")]
def private note_case_calls(var d : Dumper; var kids : array<CXCursor>) {
    for (i in range(length(kids) - 1)) {
        note_constant_p_calls(kids[i], d.refold_calls)
    }
}

// `note_case_calls` under cursor `c`
def private note_constant_p_calls(var c : CXCursor; var calls : array<CaseRewrite>) {
    clang_visitChildren(c) $(var kid, _parent) {
        if (!calls_constant_p(kid)) {
            note_constant_p_calls(kid, calls)
            return CXChildVisitResult.Continue
        }
        var args <- expr_kids(kid)
        var a : ContextValue
        let folded = length(args) == 2 && context_value(args[1], a, true)
        // the preprocessed text spells each call whole in its one file
        var file : CXFile
        var line, column, begin, end : uint
        var extent = clang_getCursorExtent(kid)
        clang_getFileLocation(clang_getRangeStart(extent), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(begin))
        clang_getFileLocation(clang_getRangeEnd(extent), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(end))
        calls |> push(CaseRewrite(begin = int(begin), end = int(end), answer = constant_p_of(folded, a)))
        return CXChildVisitResult.Continue
    }
}

// `text` with each call of `calls` overwritten by its answer and spaces, line breaks kept
def private rewritten_text(text : string; calls : array<CaseRewrite>) : string {
    var bytes <- [for (ch in text); uint8(ch)]
    for (r in calls) {
        for (i in range(r.begin, r.end)) {
            bytes[i] = i == r.begin ? uint8('0' + r.answer) : bytes[i] == uint8('\n') ? bytes[i] : uint8(' ')
        }
    }
    return string(bytes)
}

// the name the preprocessed text of the unit is parsed under, beside the main file: its `.i`
// extension makes clang read it as preprocessed, expanding no macro in its code
let REFOLD_SUFFIX = ".case-labels.i"

// the labels `register_case_value` left in `case_refolds`, folded by Sema over the unit's
// preprocessed text (`clang -E` under the unit's flags) with each such label's calls overwritten
// by their answers: there each call has a text of its own, which no other expansion, label or
// declaration reads, so one overwrite serves every label. A label pairs with the unit's by its
// function and its index among the function's labels in walk order, where both walks count alike
[arch(at="ARCHITECTURE_DUMPER.md#builtin-constant-p")]
def private refold_case_labels(var d : Dumper; var idx : CXIndex; clang : string; frontend : array<string>; args : array<string>) {
    var text : string
    // `-dD` keeps the macro definitions in their places: a pragma's arguments (`#pragma pack(push,
    // N)`), which the preprocessed text spells unexpanded, read them there
    var cmd <- [clang, "-E", "-dD"]
    cmd |> push_from(args, [d.clang_names.main])
    if (run_and_capture(cmd, text, 120.0) != 0) {
        return
    }
    let name = "{spelled_absolute(d.c_path)}{REFOLD_SUFFIX}"
    d.va_arg_texts[name] = find(text, VA_ARG) >= 0 ? text : ""
    d.refold_pass = REFOLD_NOTE
    walk_refold(d, idx, name, text, frontend)
    if (!empty(d.case_refolds)) {
        d.refold_pass = REFOLD_READ
        walk_refold(d, idx, name, rewritten_text(text, d.refold_calls), frontend)
    }
    d.refold_pass = REFOLD_NONE
}

// the labels of the unit's functions in preprocessed text `text` parsed as `name`, walked in
// `d.refold_pass`; a function whose labels the two walks count apart, or a parse with an error,
// refolds none
def private walk_refold(var d : Dumper; var idx : CXIndex; name : string; text : string; frontend : array<string>) {
    var inscope unsaved <- [CXUnsavedFile(Filename = name, Contents = text, Length = uint64(long_length(text)))]
    var unit = clang_parseTranslationUnit(idx, name, unsafe(addr(frontend[0])), length(frontend), unsafe(addr(unsaved[0])), 1u, 0u)
    var failed = unit == null
    if (unit != null) {
        for (i in urange(clang_getNumDiagnostics(unit))) {
            var diag = clang_getDiagnostic(unit, i)
            let severity = clang_getDiagnosticSeverity(diag)
            failed = failed || severity == CXDiagnosticSeverity.Error || severity == CXDiagnosticSeverity.Fatal
            clang_disposeDiagnostic(diag)
        }
        d.refold_met |> clear()
        clang_visitChildren(clang_getTranslationUnitCursor(unit)) $(var kid, _parent) {
            let fn = string(clang_getCursorSpelling(kid))
            if (clang_getCursorKind(kid) == CXCursorKind.FunctionDecl && clang_isCursorDefinition(kid) != 0u && key_exists(d.fn_cases, fn)) {
                walk_case_values(d, kid, fn)
            }
            return CXChildVisitResult.Continue
        }
        clang_disposeTranslationUnit(unit)
    }
    for (fn, labels in keys(d.fn_cases), values(d.fn_cases)) {
        if (failed || (d.refold_met?[fn] ?? 0) != length(labels)) {
            for (ordinal in labels) {
                if (key_exists(d.case_refolds, ordinal)) {
                    d.case_refolds |> erase(ordinal)
                    d.case_values |> erase(ordinal)
                }
            }
        }
    }
}

// the site and ordinal of each case label under JSON node `js` among its site's labels in tree
// order, as `register_case_values` counts them
def private number_cases(var d : Dumper; js : JsonValue?) {
    if (node_kind(js) == "CaseStmt") {
        let site = "{d.case_fn}#{begin_key(d, js)}"
        let ordinal = d.case_dump_counts?[site] ?? 0
        d.case_dump_counts[site] = ordinal + 1
        d.case_ordinals[js?["id"] ?? ""] = (site = site, ordinal = ordinal)
    }
    for (idx in range(child_count(js))) {
        number_cases(d, (js?["inner"] as _array)[idx])
    }
}

// the builtins whose value is clang's fold of the node (`register_trait_value`): a call of the
// first, and the type trait the second spells, which libclang shows as an unexposed expression
let CLASSIFY_TYPE = "__builtin_classify_type"
let TYPES_COMPATIBLE = "__builtin_types_compatible_p"

// whether cursor `c` is spelled from a `__builtin_types_compatible_p` token, by its file's text at
// the spelling location; the text of a file that never spells one is kept empty, so the pass
// pays for a comparison only where the trait is used
def private spells_types_compatible(var d : Dumper; var c : CXCursor) : bool => spells_word(c, TYPES_COMPATIBLE, d.trait_texts, d.clang_names)

// whether cursor `c` is an implicit conversion of an expression at its own location, which
// libclang shows as an unexposed expression too: the conversion of a trait is not a trait
def private wraps_own_location(var c : CXCursor) : bool {
    var wraps = false
    var at = clang_getCursorLocation(c)
    clang_visitChildren(c) $(var kid, _parent) {
        if (clang_isExpression(clang_getCursorKind(kid)) != 0u && clang_equalLocations(clang_getCursorLocation(kid), at) != 0u) {
            wraps = true
            return CXChildVisitResult.Break
        }
        return CXChildVisitResult.Continue
    }
    return wraps
}

// whether cursor `c` is spelled from a `word` token (`spells_types_compatible`), the texts of the
// files read kept in `texts`
def private spells_word(var c : CXCursor; word : string; var texts : table<string; string>; names : ClangNames) : bool {
    var file : CXFile
    var line, column, offset : uint
    clang_getSpellingLocation(clang_getCursorLocation(c), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
    let name = file_name(names, file)
    if (!key_exists(texts, name)) {
        let text = stat(name).is_reg ? fread(name) : ""
        texts[name] = find(text, word) >= 0 ? text : ""
    }
    return slice(texts?[name] ?? "", int(offset), int(offset) + length(word)) == word
}

// whether call cursor `c` calls the builtin `name`: a parameter, a local or a global of that name
// is the program's declaration, called indirectly
def private calls_builtin(var c : CXCursor; name : string) : bool =>
    string(clang_getCursorSpelling(c)) == name && clang_getCursorKind(clang_getCursorReferenced(c)) == CXCursorKind.FunctionDecl

// whether cursor `c` calls `__builtin_constant_p`, by its name or through a parenthesized callee
// (`(__builtin_constant_p)(v)`), whose call libclang names nothing
def private calls_constant_p(var c : CXCursor) : bool {
    if (clang_getCursorKind(c) != CXCursorKind.CallExpr) {
        return false
    }
    if (calls_builtin(c, CONSTANT_P)) {
        return true
    }
    let kids <- expr_kids(c)
    if (empty(kids)) {
        return false
    }
    var callee = kids[0]
    while (clang_getCursorKind(callee) == CXCursorKind.ParenExpr || clang_getCursorKind(callee) == CXCursorKind.UnexposedExpr) {
        var inscope inner <- expr_kids(callee)
        if (length(inner) != 1) {
            return false
        }
        callee = inner[0]
    }
    return clang_getCursorKind(callee) == CXCursorKind.DeclRefExpr && calls_builtin(callee, CONSTANT_P)
}

// whether a `__builtin_constant_p` call sits anywhere under cursor `c`
def private holds_constant_p(var c : CXCursor) : bool {
    var found = false
    clang_visitChildren(c) $(var kid, _parent) {
        found = calls_constant_p(kid)
        return found ? CXChildVisitResult.Break : CXChildVisitResult.Recurse
    }
    return found
}

// whether a comma operator sits anywhere under cursor `c`, casts included
def private holds_comma(var c : CXCursor) : bool {
    var found = false
    clang_visitChildren(c) $(var kid, _parent) {
        found = clang_getCursorKind(kid) == CXCursorKind.BinaryOperator && string(clang_getCursorSpelling(kid)) == ","
        return found ? CXChildVisitResult.Break : CXChildVisitResult.Recurse
    }
    return found
}

// the definition of an external file's record that `decl` declares, laid out like a program's,
// and every external record its fields hold by value; nothing for a program's record or one
// no file defines
[arch(at="ARCHITECTURE_DUMPER.md#file-policy")]
def private register_external(var d : Dumper; var decl : CXCursor) {
    let kind = clang_getCursorKind(decl)
    if (kind != CXCursorKind.StructDecl && kind != CXCursorKind.UnionDecl) {
        return
    }
    var definition = clang_getCursorDefinition(decl)
    if (clang_Cursor_isNull(definition) != 0 || in_program(d, cursor_loc(d, definition).file)) {
        return
    }
    // a record nested in an external one (`mbstate_t`'s anonymous union) is registered with it,
    // and is external all the same
    let key = instance_key(d, d.record_instances, definition)
    if (!key_exists(d.record_by_loc, key)) {
        register_record(d, definition)
    }
    let idx = d.record_by_loc?[key] ?? -1
    if (idx < 0 || key_exists(d.anchored_at_use, idx)) {
        return
    }
    d.anchored_at_use |> insert(idx)
    clang_visitChildren(definition) $(var fc, _fp) {
        if (clang_getCursorKind(fc) == CXCursorKind.FieldDecl) {
            register_external_type(d, clang_getCursorType(fc))
        }
        return CXChildVisitResult.Continue
    }
}

// `register_external` for the record a type holds by value, through arrays and typedefs
def private register_external_type(var d : Dumper; var t : CXType) {
    var canonical = clang_getCanonicalType(t)
    while (canonical.kind == CXTypeKind.ConstantArray || canonical.kind == CXTypeKind.IncompleteArray) {
        canonical = clang_getCanonicalType(clang_getArrayElementType(canonical))
    }
    if (canonical.kind == CXTypeKind.Record) {
        register_external(d, clang_getTypeDeclaration(canonical))
    }
}

// the external records a program expression reaches: a member's record (`localeconv()->
// decimal_point`) and the type `sizeof` or `_Alignof` names
def private register_external_use(var d : Dumper; var c : CXCursor) {
    let kind = clang_getCursorKind(c)
    if (kind == CXCursorKind.MemberRefExpr) {
        var field = clang_getCursorReferenced(c)
        if (clang_getCursorKind(field) == CXCursorKind.FieldDecl) {
            register_external(d, clang_getCursorSemanticParent(field))
        }
    } elif (kind == CXCursorKind.UnaryExpr) {
        // the type `sizeof` names, or its operand's (`sizeof *p`)
        clang_visitChildren(c) $(var kid, _kp) {
            let kk = clang_getCursorKind(kid)
            if (kk == CXCursorKind.TypeRef || clang_isExpression(kk) != 0u) {
                register_external_type(d, clang_getCursorType(kid))
            }
            return CXChildVisitResult.Continue
        }
    }
}

// a typedef's canonical spelling, by its name (a file-scope declaration's where the name has
// one) and by its key; a name two declarations give two types is shared (`typedef_canonical`)
def private register_typedef(var d : Dumper; var kid : CXCursor) {
    var under = clang_getTypedefDeclUnderlyingType(kid)
    var canonical = clang_getCanonicalType(under)
    let name = string(clang_getCursorSpelling(kid))
    let spelled = string(clang_getTypeSpelling(canonical))
    if ((d.typedef_spellings?[name] ?? spelled) != spelled) {
        d.shared_typedefs |> insert(name)
    }
    d.typedef_by_loc[instance_key(d, d.typedef_instances, kid)] = spelled
    if (!in_block_scope(kid)) {
        d.file_typedefs |> insert(name)
        d.typedef_spellings[name] = spelled
    } elif (!key_exists(d.file_typedefs, name)) {
        d.typedef_spellings[name] = spelled
    }
    // the msvc `va_list` is canonically a `char *`, so a typedef is one by its declaration chain
    if (typedef_reaches_va(kid)) {
        d.va_names |> insert(name)
    } else {
        d.other_names |> insert(name)
    }
    if (in_program(d, cursor_loc(d, kid).file)) {
        // a `typeof`'s operand defines a record or an enum under a program's typedef
        walk_records(d, kid)
    }
}

def private walk_records(var d : Dumper; var c : CXCursor) {
    // a statement expression's declaration statements are no block's the dump is sure to write
    let stmt_expr = clang_getCursorKind(c) == CXCursorKind.StmtExpr
    d.stmt_exprs += stmt_expr ? 1 : 0
    var value = designated_value(d, c)
    clang_visitChildren(c) $(var kid, _parent) {
        let kind = clang_getCursorKind(kid)
        if (kind == CXCursorKind.VarDecl) {
            note_initialized_var(d, kid)
        }
        // a file outside the program spells a part of a program's function, a block, too
        if (kind != CXCursorKind.TypedefDecl && kind != CXCursorKind.MacroDefinition && clang_getCursorKind(c) == CXCursorKind.TranslationUnit && !in_program(d, cursor_loc(d, kid).file)) {
            return CXChildVisitResult.Continue
        }
        let unwritten = (clang_Cursor_isNull(value) == 0 && clang_equalCursors(kid, value) == 0u) || in_type_operand(d, c, kid)
        d.unwritten_exprs += unwritten ? 1 : 0
        walk_kid(d, kid, kind, clang_getCursorKind(c))
        d.unwritten_exprs -= unwritten ? 1 : 0
        return CXChildVisitResult.Continue
    }
    d.stmt_exprs -= stmt_expr ? 1 : 0
}

// child `kid` of kind `kind` the walk meets under a cursor of kind `parent` (`walk_records`):
// registered by its kind, and walked into where its children can hold what the walk registers
def private walk_kid(var d : Dumper; var kid : CXCursor; kind : CXCursorKind; parent : CXCursorKind) {
    if (kind == CXCursorKind.FunctionDecl) {
        d.unit_names |> insert(string(clang_getCursorSpelling(kid)))
        register_section(d, kid)
        if (clang_isCursorDefinition(kid) != 0u) {
            register_case_values(d, kid)
            register_condition_folds(d, kid)
            if (!d.entry_pass) {
                register_entry_sizes(d, kid)
            } else {
                check_entry_bound(d, kid)
            }
        }
    }
    register_typeof_site(d, kid, kind)
    if ((kind == CXCursorKind.StructDecl || kind == CXCursorKind.UnionDecl) && clang_isCursorDefinition(kid) != 0u) {
        register_walked_record(d, kid, parent)
        // the walk does not enter a record, whose members can spell a `typeof`
        note_typeofs(d, kid)
    } elif (kind == CXCursorKind.EnumDecl && clang_isCursorDefinition(kid) != 0u) {
        register_walked_enum(d, kid, parent)
    } elif (kind == CXCursorKind.VarDecl) {
        d.unit_names |> insert(string(clang_getCursorSpelling(kid)))
        register_section(d, kid)
        register_dims(d, kid)
        register_static_folds(d, kid)
        // a variable of an external record (`struct tm ts;`) needs its layout
        register_external_type(d, clang_getCursorType(kid))
        walk_records(d, kid)
    } elif (kind == CXCursorKind.MemberRefExpr || kind == CXCursorKind.UnaryExpr) {
        register_external_use(d, kid)
        if (kind == CXCursorKind.UnaryExpr) {
            register_trait_value(d, kid)
        }
        walk_records(d, kid)
    } elif (kind == CXCursorKind.UnexposedExpr) {
        register_offsetof(d, kid)
        if (spells_types_compatible(d, kid) && !wraps_own_location(kid)) {
            register_trait_value(d, kid)
        }
        walk_records(d, kid)
    } elif (kind == CXCursorKind.CallExpr) {
        register_constant_p(d, kid)
        register_fp_call_fold(d, kid)
        // a call of a program's own declaration of the name has no value clang's evaluator
        // folds, so only the builtin's registers one
        if (string(clang_getCursorSpelling(kid)) == CLASSIFY_TYPE) {
            register_trait_value(d, kid)
        }
        walk_records(d, kid)
    } elif (kind == CXCursorKind.AsmStmt) {
        register_asm(d, kid)
        walk_records(d, kid)
    } elif (kind == CXCursorKind.InitListExpr) {
        walk_init_list(d, kid)
    } elif (kind == CXCursorKind.DeclRefExpr) {
        // a reference to an enum constant resolves by its location, since C scopes let
        // two enums of one file spell the same constant name
        let ref = enum_constant_of(d, kid)
        // a designation's index or a type operand's expression: the dump holds no node of it
        if (is_constant(ref) && d.unwritten_exprs == 0) {
            d.enum_ref_by_loc[instance_key(d, d.enum_ref_instances, kid)] = ref
        }
    } elif (kind == CXCursorKind.MacroExpansion) {
        register_macro_expansion(d, kid)
        register_pragma_macro(d, kid)
        register_pragma_line_use(d, kid)
    } elif (kind == CXCursorKind.MacroDefinition) {
        register_macro_definition(d, kid)
        register_pragma_definition(d, kid)
    } elif (kind == CXCursorKind.TypedefDecl) {
        register_typedef(d, kid)
    } else {
        walk_records(d, kid)
    }
}

// an item of an initializer list holding a designation: its place (`walk_designated_list`),
// whether it is a braced list, whose own items a later item can override one by one, the item it
// lies in, and for a
// GNU range the level the range is at (-1 for none) and its last position there
struct PlacedItem {
    path : string
    braced : bool
    // the braced item whose list holds this one (-1 in the outermost list)
    parent : int
    range_level : int
    range_last : int64
}

// the positions a place spells, one per level
def private place_parts(path : string) : array<int64> => <- [for (part in split(path, ".")); to_int64(part); where !empty(part)]

// whether item `outer` initializes the subobject at place `path`, or one enclosing it: its place
// encloses `path`, or for a range one of the places the range spans does; never for an item
// whose place the walk does not give
def private covers(outer : PlacedItem; path : string) : bool {
    if (find(path, "?") >= 0 || find(outer.path, "?") >= 0) {
        return false
    } elif (outer.range_level < 0) {
        return path |> starts_with(outer.path)
    }
    let inner <- place_parts(path)
    let spans <- place_parts(outer.path)
    if (length(inner) < length(spans)) {
        return false
    }
    for (j in range(length(spans))) {
        let within = j == outer.range_level ? spans[j] <= inner[j] && inner[j] <= outer.range_last : spans[j] == inner[j]
        if (!within) {
            return false
        }
    }
    return true
}

// `v` in 20 digits with leading zeros: places compare as text in the order of their positions
def private padded(v : int64) : string {
    let digits = "{v}"
    return "{repeat("0", 20 - length(digits))}{digits}"
}

// one level of the object an initializer list of a designation places items in: its type, the
// position of the current subobject in it (-1 before the first), the position its place spells
// (a range's first), and how many subobjects it has (-1 unbounded)
struct ObjectLevel {
    ty : CXType
    index : int64
    place : int64
    size : int64
}

// the items of initializer list `list` under a list holding a designation, each walked with its
// place in the outermost list (`d.object_path`): the list's own place, then one position per
// level down to the subobject the item initializes - as C99 6.7.8p17-20 place it: a designation
// sets the levels its designators name, an item without one takes the subobject after the
// previous one, and an expression of no aggregate type for an aggregate subobject goes into its
// first scalar, braces elided. A list with an item whose place this does not give is noted
// (`unplaced_lists`)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#designated-places")]
def private walk_designated_list(var d : Dumper; var list : CXCursor) {
    let prefix = d.object_path
    let parent = empty(prefix) ? -1 : d.object_item
    var levels : array<ObjectLevel>
    var ty = clang_getCanonicalType(clang_getCursorType(list))
    levels |> push(ObjectLevel(ty = ty, index = -1l, place = -1l, size = object_size(ty)))
    clang_visitChildren(list) $(var item, _parent) {
        var value = designation_value(d, item)
        let designated = clang_Cursor_isNull(value) == 0
        var range_level = -1
        var placed = designated ? designate(d, item, levels, range_level) : advance(levels)
        if (!designated) {
            value = item
        }
        if (placed && clang_getCursorKind(value) != CXCursorKind.InitListExpr) {
            placed = elide(levels, clang_getCanonicalType(clang_getCursorType(value)))
        }
        d.object_path = prefix
        for (level in levels) {
            d.object_path += "{padded(level.place)}."
        }
        let braced = clang_getCursorKind(value) == CXCursorKind.InitListExpr
        // a range's level counts the levels of the lists enclosing this one too
        let outer_levels = length(place_parts(prefix))
        var current = PlacedItem(path = d.object_path, braced = braced, range_level = range_level >= 0 ? outer_levels + range_level : -1, range_last = range_level >= 0 ? levels[range_level].index : -1l, parent = parent)
        var items & = unsafe(d.list_items[d.object_list])
        for (earlier in items) {
            // an item inside an earlier expression of aggregate type overrides a part of one node
            // the dump holds
            let deeper = length(place_parts(d.object_path)) > length(place_parts(earlier.path))
            placed = placed && (!covers(earlier, d.object_path) || !deeper || earlier.braced)
        }
        if (!placed) {
            d.unplaced_lists |> insert(d.object_list)
            d.object_path = "{prefix}?"
            current.path = d.object_path
        }
        d.object_item = length(items)
        items |> push(current)
        let unwritten = in_type_operand(d, list, item)
        d.unwritten_exprs += unwritten ? 1 : 0
        walk_kid(d, item, clang_getCursorKind(item), CXCursorKind.InitListExpr)
        d.unwritten_exprs -= unwritten ? 1 : 0
        return CXChildVisitResult.Continue
    }
}

// the value of designation `c` - an `UnexposedExpr` of type `void` over its designators (member
// references, index expressions) and the value, the last child - in the C99 form or GNU's old
// `member: value` form, whose first child is a member reference; a null cursor where `c` is no
// designation
def private designation_value(var d : Dumper; var c : CXCursor) : CXCursor {
    var value = clang_getNullCursor()
    if (clang_getCursorKind(c) != CXCursorKind.UnexposedExpr || clang_getCursorType(c).kind != CXTypeKind.Void) {
        return value
    }
    var kids = 0
    var first_member = false
    clang_visitChildren(c) $(var kid, _parent) {
        first_member = first_member || (kids == 0 && clang_getCursorKind(kid) == CXCursorKind.MemberRef)
        value = kid
        kids++
        return CXChildVisitResult.Continue
    }
    let spelled = first_member || clang_Cursor_isNull(designated_value(d, c)) == 0
    return spelled && kids >= 2 && clang_isExpression(clang_getCursorKind(value)) != 0u ? value : clang_getNullCursor()
}

// whether member cursor `fc` of a record is a subobject an initializer list places an item in:
// a named field (an unnamed bit-field takes none), or an anonymous member, whose record libclang
// visits in place of its implicit field
def private is_subobject(var fc : CXCursor) : bool {
    let fk = clang_getCursorKind(fc)
    if (fk == CXCursorKind.FieldDecl) {
        return !empty(string(clang_getCursorSpelling(fc)))
    }
    return (fk == CXCursorKind.StructDecl || fk == CXCursorKind.UnionDecl) && clang_Cursor_isAnonymousRecordDecl(fc) != 0u
}

// the subobjects of an object of canonical type `ty` (`is_subobject`), for a record
def private subobjects(var ty : CXType) : array<CXCursor> {
    var members : array<CXCursor>
    clang_visitChildren(clang_getTypeDeclaration(ty)) $(var fc, _parent) {
        if (is_subobject(fc)) {
            members |> push(fc)
        }
        return CXChildVisitResult.Continue
    }
    return <- members
}

// how many subobjects an object of canonical type `ty` has: an array's length (-1 unbounded),
// a record's members (`is_subobject`), 0 for a scalar
def private object_size(var ty : CXType) : int64 {
    if (ty.kind == CXTypeKind.ConstantArray) {
        return clang_getArraySize(ty)
    } elif (ty.kind == CXTypeKind.IncompleteArray) {
        return -1l
    } elif (ty.kind != CXTypeKind.Record) {
        return 0l
    }
    return long_length(subobjects(ty))
}

// the canonical type of subobject `index` of an object of canonical type `ty` (`object_size`)
def private subobject_type(var ty : CXType; index : int64) : CXType {
    if (ty.kind != CXTypeKind.Record) {
        return clang_getCanonicalType(clang_getArrayElementType(ty))
    }
    var members <- subobjects(ty)
    return index >= 0l && index < long_length(members) ? clang_getCanonicalType(clang_getCursorType(members[index])) : clang_getArrayElementType(ty)
}

// the positions the member member reference `ref` names takes in a record of canonical type `ty`,
// one per level down through the anonymous members enclosing it; libclang spells an anonymous
// member's implicit reference with no name, which names the anonymous member of its type; empty
// where it names none
def private member_path(var ty : CXType; var ref : CXCursor) : array<int64> {
    var path : array<int64>
    if (ty.kind != CXTypeKind.Record) {
        return <- path
    }
    let name = string(clang_getCursorSpelling(ref))
    var inscope members <- subobjects(ty)
    for (at in range(length(members))) {
        if (empty(name)) {
            if (clang_getCursorKind(members[at]) != CXCursorKind.FieldDecl && clang_equalTypes(clang_getCanonicalType(clang_getCursorType(members[at])), clang_getCanonicalType(clang_getCursorType(ref))) != 0u) {
                path |> push(int64(at))
                return <- path
            }
        } elif (clang_getCursorKind(members[at]) == CXCursorKind.FieldDecl) {
            if (string(clang_getCursorSpelling(members[at])) == name) {
                path |> push(int64(at))
                return <- path
            }
        } else {
            var inscope inner <- member_path(clang_getCanonicalType(clang_getCursorType(members[at])), ref)
            if (!empty(inner)) {
                path |> push(int64(at))
                path |> push(inner)
                return <- path
            }
        }
    }
    return <- path
}

// the levels designation `c` names from the list's own level: a member reference names a
// member's position, an index expression clang folds an element's, two index expressions a
// GNU range `[a ... b]` (its place `a`, the next item after `b`, its level in `range_level`)
// (`spells_range`); false where the designators name no place the walk gives
def private designate(var d : Dumper; var c : CXCursor; var levels : array<ObjectLevel>; var range_level : int&) : bool {
    levels |> resize(1)
    var designators : array<CXCursor>
    clang_visitChildren(c) $(var kid, _parent) {
        designators |> push(kid)
        return CXChildVisitResult.Continue
    }
    designators |> pop()
    var placed = true
    var i = 0
    while (placed && i < length(designators)) {
        if (i > 0) {
            var up = levels[length(levels) - 1]
            var ty = subobject_type(up.ty, up.index)
            levels |> push(ObjectLevel(ty = ty, index = -1l, place = -1l, size = object_size(ty)))
        }
        if (clang_getCursorKind(designators[i]) == CXCursorKind.MemberRef) {
            // a member of no record names no place: `member_path` finds none there
            var ty = levels[length(levels) - 1].ty
            var inscope path <- member_path(ty, designators[i])
            placed = !empty(path)
            for (at, position in iter_range(path), path) {
                if (at > 0) {
                    var anonymous = levels[length(levels) - 1]
                    var inner = subobject_type(anonymous.ty, anonymous.index)
                    levels |> push(ObjectLevel(ty = inner, index = -1l, place = -1l, size = object_size(inner)))
                }
                levels[length(levels) - 1].index = position
                levels[length(levels) - 1].place = position
            }
        } else {
            var level & = unsafe(levels[length(levels) - 1])
            let indexed = level.ty.kind == CXTypeKind.ConstantArray || level.ty.kind == CXTypeKind.IncompleteArray
            level.index = indexed ? folded_index(designators[i]) : -1l
            level.place = level.index
            if (i + 1 < length(designators) && clang_getCursorKind(designators[i + 1]) != CXCursorKind.MemberRef) {
                // an element of no array type takes no second index: two index expressions are a range
                let element = clang_getCanonicalType(clang_getArrayElementType(level.ty)).kind
                var ranged = element != CXTypeKind.ConstantArray && element != CXTypeKind.IncompleteArray ? 1 : spells_range(d, designators[i], designators[i + 1])
                if (ranged < 0 && i == 0) {
                    ranged = first_bracket_ranges(d, c)
                }
                if (ranged == 1) {
                    level.index = folded_index(designators[i + 1])
                    range_level = length(levels) - 1
                    i++
                }
                placed = ranged >= 0
            }
        }
        placed = placed && levels[length(levels) - 1].index >= 0l && levels[length(levels) - 1].place >= 0l
        i++
    }
    return placed
}

// clang's fold of index expression `c`, -1 where it gives none
def private folded_index(var c : CXCursor) : int64 {
    var res = clang_Cursor_Evaluate(c)
    if (res == null) {
        return -1l
    }
    let v = clang_EvalResult_getKind(res) == CXEvalResultKind.Int ? clang_EvalResult_getAsLongLong(res) : -1l
    clang_EvalResult_dispose(res)
    return v
}

// whether index expressions `a` and `b`, one after the other in a designation, spell a GNU range
// `[a ... b]`: 1 where the text from `a` to `b` holds the `...`, 0 where it holds a `]`, -1 where
// they are spelled in no one text (a macro spells one of them)
def private spells_range(var d : Dumper; var a, b : CXCursor) : int {
    var file_a, file_b : CXFile
    var line, column, begin_a, begin_b : uint
    clang_getSpellingLocation(clang_getRangeStart(clang_getCursorExtent(a)), safe_addr(file_a), safe_addr(line), safe_addr(column), safe_addr(begin_a))
    clang_getSpellingLocation(clang_getRangeStart(clang_getCursorExtent(b)), safe_addr(file_b), safe_addr(line), safe_addr(column), safe_addr(begin_b))
    let name = file_name(d.clang_names, file_a)
    if (empty(name) || name != file_name(d.clang_names, file_b) || begin_a >= begin_b) {
        return -1
    }
    if (!key_exists(d.source_texts, name)) {
        d.source_texts[name] = stat(name).is_reg ? fread(name) : ""
    }
    let between = slice(d.source_texts[name], int(begin_a), int(begin_b))
    return find(between, "...") >= 0 ? 1 : find(between, "]") >= 0 ? 0 : -1
}

// whether the first designator of designation `c`, whose index expressions are spelled apart, is
// a GNU range by its own text, from the `[` the designation starts at to the first `]` on its
// line (a macro whose body spells `[a ... b]` or `[a][b]`): 1 where it holds the `...`, 0 where
// it holds none, -1 where no `]` closes it there
def private first_bracket_ranges(var d : Dumper; var c : CXCursor) : int {
    var file : CXFile
    var line, column, begin : uint
    clang_getSpellingLocation(clang_getRangeStart(clang_getCursorExtent(c)), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(begin))
    let name = file_name(d.clang_names, file)
    if (empty(name)) {
        return -1
    }
    if (!key_exists(d.source_texts, name)) {
        d.source_texts[name] = stat(name).is_reg ? fread(name) : ""
    }
    let rest = slice(d.source_texts[name], int(begin))
    let line_end = find(rest, "\n")
    let group = slice(rest, 0, line_end < 0 ? length(rest) : line_end)
    let close = find(group, "]")
    if (!(group |> starts_with("[")) || close <= 0) {
        return -1
    }
    return find(slice(group, 0, close), "...") >= 0 ? 1 : 0
}

// the place after the current subobject (C99 6.7.8p17): the next position at the deepest level,
// a level past its last left for the next of the level above; false past the list's own object
def private advance(var levels : array<ObjectLevel>) : bool {
    while (true) {
        var level & = unsafe(levels[length(levels) - 1])
        // the members of a union share one place: the next after any of them is past the union
        let is_union = level.ty.kind == CXTypeKind.Record && clang_getCursorKind(clang_getTypeDeclaration(level.ty)) == CXCursorKind.UnionDecl
        level.index = is_union && level.index >= 0l ? level.size : level.index + 1l
        level.place = level.index
        if (level.size == -2l) {
            return false
        } elif (level.size < 0l || level.index < level.size) {
            return true
        } elif (length(levels) == 1) {
            return false
        }
        levels |> pop()
    }
    return false
}

// the levels an item of canonical type `ty` goes down to from its subobject: into the first
// subobject while that is an aggregate the item is no value of (C99 6.7.8p13, p20), an array
// no item of array type (a string literal); false at a record with an anonymous member
def private elide(var levels : array<ObjectLevel>; var ty : CXType) : bool {
    while (true) {
        var level = levels[length(levels) - 1]
        var sub = subobject_type(level.ty, level.index)
        let aggregate = sub.kind == CXTypeKind.Record || sub.kind == CXTypeKind.ConstantArray || sub.kind == CXTypeKind.IncompleteArray
        if (!aggregate || clang_equalTypes(sub, ty) != 0u || (sub.kind != CXTypeKind.Record && ty.kind == CXTypeKind.ConstantArray)) {
            return true
        }
        let size = object_size(sub)
        if (size == -2l) {
            return false
        }
        levels |> push(ObjectLevel(ty = sub, index = 0l, place = 0l, size = size))
    }
    return false
}

// initializer list `list`, noting whether the outermost list enclosing it holds a designation,
// whose items the walk places (`walk_designated_list`)
def private walk_init_list(var d : Dumper; var list : CXCursor) {
    let outer = d.designated_list
    let outer_list = d.object_list
    let outer_path = d.object_path
    d.designated_list = d.init_lists > 0 ? outer : holds_designation(d, list)
    if (d.designated_list && d.init_lists == 0) {
        d.object_lists++
        d.object_list = d.object_lists
        d.object_path = ""
    }
    d.init_lists++
    if (d.designated_list) {
        walk_designated_list(d, list)
    } else {
        walk_records(d, list)
    }
    d.init_lists--
    d.designated_list = outer
    d.object_list = outer_list
    d.object_path = outer_path
}

// whether a designation (`designation_value`) sits anywhere under cursor `c`
def private holds_designation(var d : Dumper; var c : CXCursor) : bool {
    var found = false
    clang_visitChildren(c) $(var kid, _parent) {
        found = clang_Cursor_isNull(designation_value(d, kid)) == 0 || holds_designation(d, kid)
        return found ? CXChildVisitResult.Break : CXChildVisitResult.Continue
    }
    return found
}

// the value of designation `c` (`[i] = v`, `.m = v`, `[i ... j] = v`), its last expression
// child, which the semantic form holds; a null cursor where `c` is no designation, an
// `UnexposedExpr` whose first token, a `[` or a `.`, is no child's
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#instance-keys")]
def private designated_value(var d : Dumper; var c : CXCursor) : CXCursor {
    var value = clang_getNullCursor()
    if (clang_getCursorKind(c) != CXCursorKind.UnexposedExpr) {
        return value
    }
    clang_visitChildren(c) $(var kid, _parent) {
        if (clang_isExpression(clang_getCursorKind(kid)) != 0u) {
            value = kid
        }
        return CXChildVisitResult.Continue
    }
    var file : CXFile
    var line, column, offset : uint
    clang_getSpellingLocation(clang_getRangeStart(clang_getCursorExtent(c)), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
    let name = file_name(d.clang_names, file)
    if (!key_exists(d.source_texts, name)) {
        d.source_texts[name] = stat(name).is_reg ? fread(name) : ""
    }
    var first = 0
    peek_data(d.source_texts[name]) $(view) {
        first = int(offset) < length(view) ? int(view[int(offset)]) : 0
    }
    return first == '[' || first == '.' ? value : clang_getNullCursor()
}

// record definition `c` the walk meets under a cursor of kind `parent`: registered, and anchored
// where it is first interned when it is a block's that libclang first meets outside a declaration
// statement, or in a statement expression's declaration statement, which the dump does not write
// where the statement expression is a `typeof`'s operand
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#unwalked-records")]
def private register_walked_record(var d : Dumper; var c : CXCursor; parent : CXCursorKind) {
    let first = !key_exists(d.record_by_loc, instance_key(d, d.record_instances, c))
    register_record(d, c)
    if (first && in_block_scope(c) && (parent != CXCursorKind.DeclStmt || d.stmt_exprs > 0)) {
        anchor_unwalked(d, c, parent != CXCursorKind.DeclStmt)
    }
}

// enum definition `c` the walk meets under a cursor of kind `parent`: registered, and anchored
// where it is first interned where `register_walked_record` anchors a record so
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#unwalked-records")]
def private register_walked_enum(var d : Dumper; var c : CXCursor; parent : CXCursorKind) {
    let instance = instance_key(d, d.enum_instances, c)
    let first = !key_exists(d.enum_by_loc, instance)
    register_enum(d, c)
    if (first && in_block_scope(c) && (parent != CXCursorKind.DeclStmt || d.stmt_exprs > 0)) {
        d.enums_at_use |> insert(d.enum_by_loc?[instance] ?? -1)
    }
}

// a block's record that libclang first meets outside a declaration statement (the operand of a
// `typeof`, a `sizeof`, a cast or a compound literal, a parameter list), which clang's dump writes
// no declaration of, and the records nested in it, are anchored where they are first interned; one
// `scoped` this way hides an outer definition of its tag (`open_unwalked_tags`), where one a
// declaration statement defines does that from its declaration (`anchor_type`)
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#unwalked-records")]
def private anchor_unwalked(var d : Dumper; var c : CXCursor; scoped : bool) {
    let ridx = d.record_by_loc?[instance_key(d, d.record_instances, c)] ?? -1
    d.anchored_at_use |> insert(ridx)
    if (scoped) {
        var file : CXFile
        var line, column, offset : uint
        clang_getExpansionLocation(clang_getCursorLocation(c), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
        d.unwalked_at |> push(UnwalkedAt(file = canonical_file(d, file_name(d.clang_names, file)), offset = int64(offset), ridx = ridx))
    }
    clang_visitChildren(c) $(var fc, _fp) {
        let fk = clang_getCursorKind(fc)
        if ((fk == CXCursorKind.StructDecl || fk == CXCursorKind.UnionDecl) && clang_isCursorDefinition(fc) != 0u) {
            anchor_unwalked(d, fc, scoped)
        }
        return CXChildVisitResult.Continue
    }
}

// a macro expansion in a program file: where its name stands, keyed to its definition; a system
// header's function-like macro is none of the program's, and an object-like one is kept only to
// find where an expansion's tokens are spelled
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#fn-macros")]
def private register_macro_expansion(var d : Dumper; var c : CXCursor) {
    var target = clang_getCursorReferenced(c)
    if (clang_Cursor_isNull(target) != 0) {
        return
    }
    var file, def_file : CXFile
    var line, column, offset, def_line, def_offset : uint
    clang_getSpellingLocation(clang_getCursorLocation(c), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
    clang_getSpellingLocation(clang_getCursorLocation(target), safe_addr(def_file), safe_addr(def_line), safe_addr(column), safe_addr(def_offset))
    let given = file_name(d.clang_names, def_file)
    let def_at = canonical_file(d, given)
    let at = canonical_file(d, file_name(d.clang_names, file))
    if (empty(def_at) || empty(at)) {
        return
    }
    let fn_like = clang_Cursor_isMacroFunctionLike(target) != 0u
    if ((fn_like && !in_program(d, given)) || !in_program(d, file_name(d.clang_names, file))) {
        return
    }
    let idx = macro_def_index(d.fn_macros, string(clang_getCursorSpelling(target)), def_at, given, int(def_line), int(def_offset), fn_like)
    macro_expansion_at(d.fn_macros, at, int(offset), idx)
}

// a macro definition of a program file, which a body may call by its name; a system header's
// function-like macro is only named, so a body calling it is followed no further
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#fn-macros")]
def private register_macro_definition(var d : Dumper; var c : CXCursor) {
    var file : CXFile
    var line, column, offset : uint
    clang_getSpellingLocation(clang_getCursorLocation(c), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
    let given = file_name(d.clang_names, file)
    let at = canonical_file(d, given)
    if (empty(at)) {
        return
    }
    let fn_like = clang_Cursor_isMacroFunctionLike(c) != 0u
    if (!in_program(d, given)) {
        if (fn_like) {
            system_macro(d.fn_macros, string(clang_getCursorSpelling(c)))
        }
    } else {
        macro_def_index(d.fn_macros, string(clang_getCursorSpelling(c)), at, given, int(line), int(offset), fn_like)
    }
}

// libclang's `CXTranslationUnit_DetailedPreprocessingRecord`, which dasClangBind exports only as a type
let private DETAILED_PREPROCESSING_RECORD = 1u

// the parameter sizes of function definition `fn` that clang evaluates on every entry (C99
// 6.9.1p10), which its dump does not keep: one helper per outer size of a variably modified
// parameter, `static void __c2das_size_<offset>(<earlier parameters>) { <size>; }`, appended in
// the file's copy right after the definition's `}`, so the re-dump types the size in the scope C
// gives it and no line of the source moves. A definition a macro expands, or whose size, `}`
// or parameter lies in another file, has no text to append to: one whose size may have an effect
// is refused
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private register_entry_sizes(var d : Dumper; var fn : CXCursor) {
    var params : array<CXCursor>
    var close_file : CXFile
    var close_at = -1
    clang_visitChildren(fn) $(var kid, _parent) {
        let kind = clang_getCursorKind(kid)
        if (kind == CXCursorKind.ParmDecl) {
            params |> push(kid)
        } elif (kind == CXCursorKind.CompoundStmt) {
            close_at = spelled_offset(clang_getRangeEnd(clang_getCursorExtent(kid)), close_file) - 1
        }
        return CXChildVisitResult.Continue
    }
    let knr = clang_getCursorType(fn).kind == CXTypeKind.FunctionNoProto
    var inscope pending : array<EntrySize>
    var earlier_words, bound_words : table<string>
    for (p in params) {
        var size = size_cursor(p)
        if (clang_Cursor_isNull(size) != 0) {
            continue
        }
        var name_file, end_file : CXFile
        let name_at = spelled_offset(clang_getCursorLocation(p), name_file)
        expanded_offset(clang_getRangeEnd(clang_getCursorExtent(p)), end_file)
        let path = file_path(d, close_file)
        var places : array<EntryToken>
        let bound = close_at < 0 || name_at < 0 || path != file_path(d, name_file) || path != file_path(d, end_file) ? "" : bound_text(p, name_at, places)
        if (empty(bound)) {
            if (cursor_has_effect(size)) {
                // queue row 129: the sizes are not read from the cursor tree
                fail(d, "a parameter size whose brackets or definition a macro expands, or spread over files, is not lowered: no text of the file opens the definition with it", cursor_loc(d, size))
            }
            continue
        }
        var inscope earlier : array<string>
        for (q in params) {
            var q_file : CXFile
            let q_at = spelled_offset(clang_getCursorLocation(q), q_file)
            if (q_at >= 0 && q_at < name_at) {
                earlier |> push(knr ? "__typeof__({string(clang_getTypeSpelling(clang_getCursorType(q)))}) {string(clang_getCursorSpelling(q))}" : token_text(q))
            }
        }
        for (e in earlier) {
            add_words(earlier_words, e)
        }
        add_words(bound_words, bound)
        earlier |> push("int (*{ENTRY_BOUND})[{bound}]")
        let text = "({join(earlier, ", ")}) \{ {bound}; \}"
        pending |> emplace(EntrySize(at = close_at + 1, param_at = name_at, text = text, name = file_name(d.clang_names, close_file),
            tokens <- places, bound_at = length(text) - length(bound) * 2 - 8, body_at = length(text) - length(bound) - 3,
            fn_name = string(clang_getCursorSpelling(fn)), effect = cursor_has_effect(size), size_at = cursor_loc(d, size)))
    }
    return if (empty(pending))
    var fn_file : CXFile
    let fn_at = expanded_offset(clang_getRangeStart(clang_getCursorExtent(fn)), fn_file)
    place_entry_sizes(d, file_path(d, close_file), fn_at, pending, earlier_words, bound_words)
}

// a definition's helpers `pending` added to file `path`'s, unless the helper's text after the
// `}` would not read the definition's parameters: a macro their text spells defined again or
// undefined in the body, or a file the unit includes more than once, where one text after the `}`
// serves every inclusion. Then a size that may have an effect is refused at its place and pure
// sizes, which add no entry statement, take no helper
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-refusals")]
def private place_entry_sizes(var d : Dumper; path : string; fn_at : int; var pending : array<EntrySize>; earlier_words, bound_words : table<string>) {
    var effect = false
    var effect_at : CirLoc
    for (size in pending) {
        if (!effect && size.effect) {
            effect = true
            effect_at = size.size_at
        }
    }
    let text = stat(path).is_reg ? fread(path) : ""
    if (macro_redefined_in_body(text, fn_at, pending[0].at, earlier_words, bound_words)) {
        if (effect) {
            // queue row 129: the sizes are not read from the cursor tree
            fail(d, "a parameter size that may have an effect is not lowered where a macro the definition's parameters spell is defined again before the end of its body: its entry statement, typed after the body, would expand the other definition", effect_at)
        }
        return
    }
    let first = pending[0].at
    let key = "{path}|{first}"
    if (!key_exists(d.entry_sizes, path)) {
        d.entry_sizes[path] <- array<EntrySize>()
    }
    var twice = key_exists(d.entry_twice, key)
    for (size in d.entry_sizes[path]) {
        if (size.at == first) {
            twice = true
            if (!effect && size.effect) {
                effect = true
                effect_at = size.size_at
            }
        }
    }
    if (twice) {
        d.entry_twice |> insert(key)
        if (effect) {
            // queue row 129: the sizes are not read from the cursor tree
            fail(d, "a parameter size that may have an effect is not lowered where the definition lies in a file the unit includes more than once: one text after its `}` serves every inclusion", effect_at)
            return
        }
        var kept : array<EntrySize>
        for (size in d.entry_sizes[path]) {
            if (size.at != first) {
                kept |> emplace(size)
            }
        }
        if (empty(kept)) {
            d.entry_sizes |> erase(path)
        } else {
            d.entry_sizes[path] <- kept
        }
        return
    }
    let room = length(d.entry_sizes[path]) + length(pending)
    d.entry_sizes[path] |> reserve(room)
    for (size in pending) {
        d.entry_sizes[path] |> emplace(size)
    }
}

// the identifiers (and numbers) of C text `text` added to `words`
def private add_words(var words : table<string>; text : string) {
    peek_data(text) $(view) {
        var start = -1
        for (i in range(length(view))) {
            let word_char = is_word_byte(int(view[i]))
            if (word_char && start < 0) {
                start = i
            } elif (!word_char && start >= 0) {
                words |> insert(slice(view, start, i))
                start = -1
            }
        }
        if (start >= 0) {
            words |> insert(slice(view, start, length(view)))
        }
    }
}

// whether byte `ch` can stand in a C identifier or number
def private is_word_byte(ch : int) : bool => is_alnum(ch) || ch == '_'

// the length of the identifier `text` starts with
def private word_length(text : string) : int {
    var end = 0
    peek_data(text) $(view) {
        while (end < length(view) && is_word_byte(int(view[end]))) {
            end++
        }
    }
    return end
}

// whether file text `text` holds, between offsets `from` and `to` (a definition's start and its
// `}`), a `#define` or `#undef` of a name the earlier parameters' text `earlier` spells,
// or a name the file's `#define` lines of such a name spell, or an `#undef` of a name the size
// spells (`size`) that no later `#define` before `to` restores
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-refusals")]
def private macro_redefined_in_body(text : string; from, to : int; earlier, size : table<string>) : bool {
    var bodies : table<string; string>
    var directives : array<tuple<at : int; verb : string; name : string>>
    let lines <- split(text, "\n")
    let offsets <- line_offsets(text)
    for (line, at in lines, offsets) {
        let lead = strip_left(line)
        continue if (!starts_with(lead, "#"))
        let rest = strip_left(slice(lead, 1))
        let verb = starts_with(rest, "define") ? "define" : starts_with(rest, "undef") ? "undef" : ""
        continue if (empty(verb))
        let after = strip_left(slice(rest, length(verb)))
        let end = word_length(after)
        continue if (end == 0)
        let name = slice(after, 0, end)
        if (verb == "define") {
            bodies[name] = "{bodies?[name] ?? ""} {slice(after, end)}"
        }
        directives |> push((at = at, verb = verb, name = name))
    }
    var closure : table<string>
    var work : array<string>
    for (w in keys(earlier)) {
        closure |> insert(w)
        work |> push(w)
    }
    while (!empty(work)) {
        let w = work[length(work) - 1]
        work |> pop()
        var inscope spelled : table<string>
        add_words(spelled, bodies?[w] ?? "")
        for (b in keys(spelled)) {
            if (!key_exists(closure, b)) {
                closure |> insert(b)
                work |> push(b)
            }
        }
    }
    var undone : table<string>
    for (dir in directives) {
        continue if (dir.at < from || dir.at >= to)
        return true if (key_exists(closure, dir.name))
        if (key_exists(size, dir.name)) {
            if (dir.verb == "undef") {
                undone |> insert(dir.name)
            } else {
                undone |> erase(dir.name)
            }
        }
    }
    return !empty(undone)
}

// the offset of each line of `text`, in `split(text, "\n")`'s order
def private line_offsets(text : string) : array<int> {
    var at <- [0]
    var i = 0
    for (ch in text) {
        i++
        if (ch == '\n') {
            at |> push(i)
        }
    }
    return <- at
}

// the prefix of an entry helper's name and the name of its bound parameter, which no C program
// spells
let private ENTRY_HELPER = "__c2das_size_"
let private ENTRY_BOUND = "__c2das_bound"

// the name of the helper of the parameter at offset `offset` of the copied file of index `file`:
// a header and the main file, or two headers, can hold a parameter at one offset
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private entry_helper_name(file, offset : int) : string => "{ENTRY_HELPER}{file}_{offset}"

// the outer size expression of parameter `p` when its type is variably modified only there (a
// null cursor otherwise: an inner bound keeps the type a VLA, refused by its type)
def private size_cursor(var p : CXCursor) : CXCursor {
    let none = clang_getNullCursor()
    var t = clang_getCursorType(p)
    if (t.kind != CXTypeKind.VariableArray || clang_getArrayElementType(t).kind == CXTypeKind.VariableArray) {
        return none
    }
    var name_file : CXFile
    let name_at = spelled_offset(clang_getCursorLocation(p), name_file)
    var found = none
    var seen = false
    clang_visitChildren(p) $(var kid, _parent) {
        if (seen || clang_isExpression(clang_getCursorKind(kid)) == 0u) {
            return CXChildVisitResult.Continue
        }
        var kfile : CXFile
        if (expanded_offset(clang_getRangeStart(clang_getCursorExtent(kid)), kfile) <= name_at) {
            return CXChildVisitResult.Continue
        }
        seen = true
        found = kid
        return CXChildVisitResult.Continue
    }
    return found
}

// the file offset of location `at` in `file`, -1 when a macro expansion places it (its spelling
// is not where it expands)
def private spelled_offset(var at : CXSourceLocation; var file : CXFile&) : int {
    var line, column, offset, s_line, s_column, s_offset : uint
    var s_file, e_file : CXFile
    clang_getExpansionLocation(at, safe_addr(e_file), safe_addr(line), safe_addr(column), safe_addr(offset))
    clang_getSpellingLocation(at, safe_addr(s_file), safe_addr(s_line), safe_addr(s_column), safe_addr(s_offset))
    file = e_file
    return s_file == e_file && s_offset == offset ? int(offset) : -1
}

// the file offset where location `at` expands: a macro's whole expansion is at its name
def private expanded_offset(var at : CXSourceLocation; var file : CXFile&) : int {
    var line, column, offset : uint
    var e_file : CXFile
    clang_getExpansionLocation(at, safe_addr(e_file), safe_addr(line), safe_addr(column), safe_addr(offset))
    file = e_file
    return e_file == null ? -1 : int(offset)
}

// the text of cursor `c`'s extent on one line, from libclang's token stream: its tokens joined by
// blanks, so no two join into another, a comment left out and a line splice inside a token
// dropped, a literal otherwise verbatim; a helper written on the line of the definition's `}`
// then moves no later line of the copy
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private token_text(var c : CXCursor) : string {
    var tu = clang_Cursor_getTranslationUnit(c)
    var tokens : CXToken?
    var count : uint
    clang_tokenize(tu, clang_getCursorExtent(c), safe_addr(tokens), safe_addr(count))
    var spelled : array<string>
    for (i in range(int(count))) {
        var tok = unsafe(tokens[i])
        continue if (clang_getTokenKind(tok) == CXTokenKind.Comment)
        spelled |> push(unspliced(string(clang_getTokenSpelling(tu, tok))))
    }
    if (tokens != null) {
        clang_disposeTokens(tu, tokens, count)
    }
    return join(spelled, " ")
}

// token spelling `text` with its line splices (a backslash before a line break) removed, as
// translation phase 2 removes them
def private unspliced(text : string) : string => replace(replace(text, "\\\r\n", ""), "\\\n", "")

// whether expression cursor `c` may have an effect, by its syntax alone: a call, a statement
// expression, an assignment or compound assignment, `++` or `--`, or a volatile-qualified operand
// anywhere in it
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private cursor_has_effect(var c : CXCursor) : bool {
    let kind = clang_getCursorKind(c)
    if (kind == CXCursorKind.CallExpr || kind == CXCursorKind.StmtExpr || kind == CXCursorKind.CompoundAssignOperator) {
        return true
    }
    if (kind == CXCursorKind.BinaryOperator) {
        let op = int(clang_getCursorBinaryOperatorKind(c))
        if (op >= int(CXBinaryOperatorKind.CXBinaryOperator_Assign) && op != int(CXBinaryOperatorKind.CXBinaryOperator_Comma)) {
            return true
        }
    }
    if (kind == CXCursorKind.UnaryOperator) {
        let op = clang_getCursorUnaryOperatorKind(c)
        if (op == CXUnaryOperatorKind.CXUnaryOperator_PostInc || op == CXUnaryOperatorKind.CXUnaryOperator_PostDec || op == CXUnaryOperatorKind.CXUnaryOperator_PreInc || op == CXUnaryOperatorKind.CXUnaryOperator_PreDec) {
            return true
        }
    }
    if (clang_isExpression(kind) != 0u && clang_isVolatileQualifiedType(clang_getCursorType(c)) != 0u) {
        return true
    }
    var effect = false
    clang_visitChildren(c) $(var kid, _parent) {
        effect = effect || cursor_has_effect(kid)
        return effect ? CXChildVisitResult.Break : CXChildVisitResult.Continue
    }
    return effect
}

// the path clang opened `file` by, absolute: a relative one is under the folder clang runs in
def private file_path(d : Dumper; var file : CXFile) : string {
    let name = file == null ? "" : string(clang_getFileName(file))
    return empty(name) || is_absolute(name) ? name : "{spelled_absolute(d.clang_names.root)}/{name}"
}

// the tokens of parameter `p`'s outer bound, from libclang's token stream of its extent: those
// between the first `[` (or `<:`) past its name, `name_at`, at the declarator's nesting and the
// `]` (or `:>`) matching it, past `static` and the qualifiers C allows there, joined by blanks;
// "" when the file spells no such bracket (a macro does). A literal's `]` and a line splice are
// then no tokens of their own, and a comment token is left out. Each token of the size goes to
// `places` with its offset in the text and its place in the source
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private bound_text(var p : CXCursor; name_at : int; var places : array<EntryToken>) : string {
    var tu = clang_Cursor_getTranslationUnit(p)
    var tokens : CXToken?
    var count : uint
    clang_tokenize(tu, clang_getCursorExtent(p), safe_addr(tokens), safe_addr(count))
    var spelled : array<string>
    var offsets : array<int>
    var at_source : array<int2>
    for (i in range(int(count))) {
        var tok = unsafe(tokens[i])
        if (clang_getTokenKind(tok) == CXTokenKind.Comment) {
            continue
        }
        var file : CXFile
        var line, column, offset : uint
        clang_getExpansionLocation(clang_getTokenLocation(tu, tok), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
        spelled |> push(unspliced(string(clang_getTokenSpelling(tu, tok))))
        offsets |> push(int(offset))
        at_source |> push(int2(int(line), int(column)))
    }
    if (tokens != null) {
        clang_disposeTokens(tu, tokens, count)
    }
    var i = 0
    while (i < length(offsets) && offsets[i] != name_at) {
        i++
    }
    var nesting = 0
    i++
    while (i < length(spelled) && !(nesting <= 0 && (spelled[i] == "[" || spelled[i] == "<:"))) {
        nesting += spelled[i] == "(" ? 1 : spelled[i] == ")" ? -1 : 0
        i++
    }
    i++
    while (i < length(spelled) && BOUND_QUALIFIERS |> key_exists(spelled[i])) {
        i++
    }
    var depth = 0
    var size : array<string>
    var text_at = 0
    while (i < length(spelled)) {
        let s = spelled[i]
        if (s == "[" || s == "<:") {
            depth++
        } elif (s == "]" || s == ":>") {
            if (depth == 0) {
                return join(size, " ")
            }
            depth--
        }
        places |> push(EntryToken(at = text_at, len = length(s), line = at_source[i].x, col = at_source[i].y))
        text_at += length(s) + 1
        size |> push(s)
        i++
    }
    places |> clear()
    return ""
}

// the words C99 6.7.5.3 and clang's GNU spellings allow between a parameter's `[` and its size
let private BOUND_QUALIFIERS <- {"static", "const", "volatile", "restrict", "__restrict", "__restrict__", "__const", "__const__", "__volatile", "__volatile__"}

// the text inside the first bracket of type spelling `t`, clang's printing of an array type's
// outer bound (`int[t(1)]`, `int (*)[t(1)]`), past `static` and the qualifiers clang prints there;
// a literal's bracket is skipped
def private printed_bound(t : string) : string {
    var from = -1
    var depth = 0
    var quote = 0
    var stop = -1
    peek_data(t) $(b) {
        var i = 0
        while (i < length(b)) {
            let c = int(b[i])
            if (quote != 0) {
                if (c == '\\') {
                    i++
                } elif (c == quote) {
                    quote = 0
                }
            } elif (c == '"' || c == '\'') {
                quote = c
            } elif (c == '[') {
                if (from < 0) {
                    from = i + 1
                } else {
                    depth++
                }
            } elif (c == ']' && from >= 0) {
                if (depth == 0) {
                    stop = i
                    break
                }
                depth--
            }
            i++
        }
    }
    if (stop < 0) {
        return t
    }
    var words <- split(slice(t, from, stop), " ")
    var first = 0
    while (first < length(words) && BOUND_QUALIFIERS |> key_exists(words[first])) {
        first++
    }
    return join([for (w in words |> subarray(first..length(words))); w], " ")
}

// in the re-dump: a definition records the outer bound of each variably modified parameter, as
// clang prints it, by the name its helper takes; the helper's last parameter, `int
// (*__c2das_bound)[<size>]`, prints the bound its text expands to after the definition. A macro
// defined again in between expands another size there, which the entry statement would run:
// refused at the size
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private check_entry_bound(var d : Dumper; var fn : CXCursor) {
    var params : array<CXCursor>
    clang_visitChildren(fn) $(var kid, _parent) {
        if (clang_getCursorKind(kid) == CXCursorKind.ParmDecl) {
            params |> push(kid)
        }
        return CXChildVisitResult.Continue
    }
    let name = string(clang_getCursorSpelling(fn))
    if (starts_with(name, ENTRY_HELPER)) {
        if (!empty(params) && key_exists(d.entry_bounds, name)) {
            let want = d.entry_bounds?[name] ?? EntryBound()
            if (want.effect && !entry_types_agree(d, name, params)) {
                // queue row 129: the sizes are not read from the cursor tree
                fail(d, "a parameter size that may have an effect is not lowered where a macro the definition's parameters spell is defined again before the end of its body: its entry statement, typed after the body, would expand the other definition", want.at)
                return
            }
            if (printed_bound(string(clang_getTypeSpelling(clang_getCursorType(params[length(params) - 1])))) != want.bound) {
                var spelled : table<string>
                add_words(spelled, token_text(params[length(params) - 1]))
                let builtin = key_exists(spelled, "__LINE__") ? "__LINE__" : key_exists(spelled, "__COUNTER__") ? "__COUNTER__" : ""
                if (!empty(builtin)) {
                    // queue row 129: the sizes are not read from the cursor tree
                    fail(d, "a parameter size that holds `{builtin}` is not lowered: the conversion does not read its value at the size's place", want.at)
                } else {
                    // queue row 129: the sizes are not read from the cursor tree
                    fail(d, "a parameter size spelled through a macro defined again before the definition's end is not lowered: its entry statement would expand the other definition", want.at)
                }
            }
        }
        return
    }
    for (p in params) {
        var size = size_cursor(p)
        if (clang_Cursor_isNull(size) == 0) {
            var file : CXFile
            let at = spelled_offset(clang_getCursorLocation(p), file)
            let helper = entry_helper_name(d.entry_files?[file_name(d.clang_names, file)] ?? -1, at)
            d.entry_bounds[helper] = EntryBound(bound = printed_bound(string(clang_getTypeSpelling(clang_getCursorType(p)))), at = cursor_loc(d, size), effect = cursor_has_effect(size))
            for (q in params) {
                d.entry_param_types["{helper}|{string(clang_getCursorSpelling(q))}"] = string(clang_getTypeSpelling(clang_getCanonicalType(clang_getCursorType(q))))
            }
        }
    }
}

// whether each parameter but the last of helper `helper`, `params`, names a parameter of its
// definition and has its type: a macro the body defines again or undefines that the copied text
// expands (from a header the body includes) renames or retypes it. An unnamed record's type,
// spelled by its place, is not compared
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-refusals")]
def private entry_types_agree(d : Dumper; helper : string; var params : array<CXCursor>) : bool {
    for (i in range(length(params) - 1)) {
        let key = "{helper}|{string(clang_getCursorSpelling(params[i]))}"
        return false if (!key_exists(d.entry_param_types, key))
        let want = d.entry_param_types?[key] ?? ""
        let got = string(clang_getTypeSpelling(clang_getCanonicalType(clang_getCursorType(params[i]))))
        continue if (find(want, "(unnamed") >= 0 || find(want, "(anonymous") >= 0)
        return false if (got != want)
    }
    return true
}

// the overlay the re-dump reads: each file of `d.entry_sizes` copied into folder `dir` with its
// helpers inserted, the YAML mapping each path to its copy (`use-external-names` off, so clang
// names the file as before); each copy's text goes to `fresh`'s source texts and its index to its
// `entry_files`, by the file's name. A helper is named by its file's index and its parameter's
// offset in the copy, where the helpers of the definitions before it have moved the parameter on
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private write_entry_overlay(var d : Dumper; dir : string; var fresh : Dumper) : string {
    var roots : array<string>
    for (path, sizes in keys(d.entry_sizes), values(d.entry_sizes)) {
        let index = length(roots)
        let text = stat(path).is_reg ? fread(path) : ""
        var inscope sorted <- clone_to_move(sizes)
        sort(sorted) <| cmp_by(_.at)
        var inscope parts : array<string>
        parts |> reserve(2 * length(sorted) + 1)
        peek_data(text) $(view) {
            var from = 0
            var grown = 0
            var shift = 0
            var line = 1
            var line_start = 0
            var line_grown = 0
            for (size in sorted) {
                if (size.at != from) {
                    shift = grown
                }
                for (at in range(from, size.at)) {
                    if (int(view[at]) == '\n') {
                        line++
                        line_start = at + 1
                        line_grown = grown
                    }
                }
                parts |> push(slice(view, from, size.at))
                from = size.at
                let head = "static void {entry_helper_name(index, size.param_at + shift)}"
                let helper = "{head}{size.text}"
                if (find(helper, "\n") >= 0 || find(helper, "\r") >= 0) {
                    d.error = "internal: the entry helper of `{size.fn_name}` ({size.name}, line {line}) holds a line break, which would move every later line of the copy"
                }
                let col = size.at - line_start + 1 + grown - line_grown
                var cols : array<int>
                for (copy in fixed_array(size.bound_at, size.body_at)) {
                    cols |> push_from([for (tok in size.tokens); col + length(head) + copy + tok.at])
                }
                fresh.entry_spans |> emplace(EntrySpan(file = size.name, line = line, from = col, to = col + length(helper), cols <- cols, tokens := size.tokens))
                parts |> push(helper)
                grown += length(helper)
            }
            parts |> push(slice(view, from))
        }
        return "" if (!empty(d.error))
        let copy = join(parts, "")
        let copy_path = path_join(dir, "{index}_{base_name(path)}")
        if (!fwrite(copy_path, copy)) {
            return ""
        }
        fresh.source_texts[sorted[0].name] = copy
        fresh.entry_files[sorted[0].name] = index
        roots |> push("\{ 'type': 'file', 'name': {yaml_quoted(path)}, 'external-contents': {yaml_quoted(copy_path)} \}")
    }
    fresh.entry_overlays = length(roots)
    let yaml = path_join(dir, "entry.yaml")
    return fwrite(yaml, "\{ 'version': 0, 'use-external-names': false, 'roots': [ {join(roots, ", ")} ] \}\n") ? yaml : ""
}

// the size whose helper an error of the re-dump at diagnostic `diag` lies in, or else after on
// its line or an earlier one of its file, else the first: the place of the size in the source
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-refusals")]
def private entry_error_size(d : Dumper; var diag : void?) : CirLoc {
    var file : CXFile
    var line, column, offset : uint
    clang_getExpansionLocation(clang_getDiagnosticLocation(diag), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
    let name = file_name(d.clang_names, file)
    var pick = 0
    for (i in range(length(d.entry_spans))) {
        let span_line = d.entry_spans[i].line
        if (d.entry_spans[i].file == name && (span_line < int(line) || (span_line == int(line) && d.entry_spans[i].from <= int(column)))) {
            pick = i
        }
    }
    return CirLoc(file = d.entry_spans[pick].file, line = d.entry_spans[pick].tokens[0].line, col = d.entry_spans[pick].tokens[0].col)
}

// path `text` as a YAML double-quoted scalar: `"` and `\\` escaped, a control byte as `\\xNN`, any
// other byte (a quote, a blank, `#`, `:`, `{`, UTF-8) as it is
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private yaml_quoted(text : string) : string {
    var parts : array<string>
    peek_data(text) $(bytes) {
        var start = 0
        for (i in range(length(bytes))) {
            let ch = int(bytes[i])
            continue if (ch != '"' && ch != '\\' && ch >= 0x20 && ch != 0x7f)
            parts |> push(slice(bytes, start, i))
            parts |> push(ch == '"' ? "\\\"" : ch == '\\' ? "\\\\" : "\\x{fmt(":02x", ch)}")
            start = i + 1
        }
        parts |> push(slice(bytes, start, length(bytes)))
    }
    return "\"{join(parts, "")}\""
}

def private collect_records(var d : Dumper; clang : string; frontend : array<string>; inputs : array<string>) {
    d.libclang_passes++
    var args : array<string>
    args |> push_from(frontend, inputs)
    var idx = clang_createIndex(0, 0)
    // the detailed record lists each macro expansion of a file with its definition
    var unit = clang_parseTranslationUnit(idx, d.clang_names.main, unsafe(addr(args[0])), length(args), null, 0u, DETAILED_PREPROCESSING_RECORD)
    if (unit != null) {
        // an error libclang meets (a header the own set lacks) leaves records and
        // typedefs out of what the pass collects
        for (i in urange(clang_getNumDiagnostics(unit))) {
            var diag = clang_getDiagnostic(unit, i)
            let severity = clang_getDiagnosticSeverity(diag)
            if (empty(d.error) && (severity == CXDiagnosticSeverity.Error || severity == CXDiagnosticSeverity.Fatal)) {
                if (d.entry_pass && !empty(d.entry_spans)) {
                    // queue row 129: the sizes are not read from the cursor tree
                    fail(d, "a parameter size is not lowered where clang cannot read it after the definition's `}`, where its entry statement is typed", entry_error_size(d, diag))
                } else {
                    d.error = "libclang: {diagnostic_text(d, diag)}"
                }
            }
            clang_disposeDiagnostic(diag)
        }
        var root = clang_getTranslationUnitCursor(unit)
        note_included_pragmas(d, root)
        d.condition_gate = d.fenv_round || spells_fenv_round(d, d.clang_names.c_path)
        walk_records(d, root)
        if (d.static_fold_missed && d.fenv_round) {
            refold_static_folds(d, idx, clang, frontend, args)
        }
        order_instances(d.typedef_instances, d.list_items)
        order_instances(d.enum_ref_instances, d.list_items)
        order_instances(d.trait_instances, d.list_items)
        order_instances(d.offsetof_instances, d.list_items)
        order_instances(d.constant_p_instances, d.list_items)
        order_instances(d.fp_call_instances, d.list_items)
        order_instances(d.enum_instances, d.list_items)
        order_instances(d.record_instances, d.list_items)
        share_enum_tags(d)
        if (!empty(d.case_refolds)) {
            refold_case_labels(d, idx, clang, frontend, args)
        }
        collect_layouts(d, root, "", d.layouts)
        name_unnamed_types(d.layouts)
        if (!empty(d.shared_tags)) {
            note_shared_exprs(d, root)
        }
        if (!empty(d.typeof_spellings)) {
            note_typeofs(d, root)
        }
        if (!empty(d.shared_typedefs) || !empty(d.typeof_spellings) || !empty(d.shared_tags)) {
            note_typed_exprs(d, root)
        }
        clang_disposeTranslationUnit(unit)
    }
    clang_disposeIndex(idx)
    name_shared_tags(d)
    for (ridx in range(length(d.records))) {
        for (fidx in range(length(d.records[ridx].fields))) {
            d.records[ridx].fields[fidx].spelling = tagged_spelling(d, d.records[ridx].fields[fidx].spelling)
        }
    }
    tag_spellings(d, d.typedef_spellings)
    tag_spellings(d, d.typedef_by_loc)
    tag_spellings(d, d.typeof_spellings)
    tag_spellings(d, d.typeof_decls)
    tag_spellings(d, d.typeof_operands)
    tag_spellings(d, d.expr_typedefs)
}

// each spelling of `spellings` with libclang's typedef-named anonymous tags given back their
// tag (`tagged_spelling`); a value of several spellings is one per line
def private tag_spellings(d : Dumper; var spellings : table<string; string>) {
    var inscope keys_of <- [for (key in keys(spellings)); key]
    for (key in keys_of) {
        var inscope tagged <- [for (spelled in split(spellings[key], "\n")); tagged_spelling(d, spelled)]
        spellings[key] = join(tagged, "\n")
    }
}

// a record spelling without its owner's scope: libclang qualifies an unnamed nested record by
// its owner, `struct Q::(unnamed at ...)`, and the dump does so for an anonymous member,
// `union S::(anonymous at ...)`; both key the record as `struct (unnamed at ...)`
def private unscoped_spelling(spelling : string) : string {
    let scope = rfind(spelling, "::(")
    if (scope < 0) {
        return spelling
    }
    // the scope follows the first tag word and runs to the last `::`; an anonymous member's own
    // scope is parenthesized (`union N::(anonymous struct)::(anonymous at f:l:c)`), and a
    // function's spells its signature (`union f(const char **)::(unnamed at f:l:c)`)
    var start = -1
    for (tag in fixed_array("struct ", "union ", "enum ")) {
        let at = find(spelling, tag)
        if (at >= 0 && (start < 0 || at + length(tag) < start)) {
            start = at + length(tag)
        }
    }
    // C spells every record and enum type with its tag word
    return start < 0 ? spelling : slice(spelling, 0, start) + slice(spelling, scope + 2)
}

// a libclang spelling in the dump's form: the leading type name, when it is an anonymous
// record's typedef name, takes its tag back
def private tagged_spelling(d : Dumper; raw : string) : string {
    let spelling = unscoped_spelling(raw)
    var head = length(spelling)
    for (stop in [find(spelling, " "), find(spelling, "*"), find(spelling, "[")]) {
        if (stop >= 0 && stop < head) {
            head = stop
        }
    }
    let tagged = d.anon_spellings?[slice(spelling, 0, head)] ?? ""
    return empty(tagged) ? spelling : tagged + slice(spelling, head)
}

def private intern(var d : Dumper; key : string; var t : CirType) : int {
    let known = d.type_index?[key] ?? -1
    if (known >= 0) {
        return known
    }
    let idx = length(d.tu.types)
    d.tu.types |> emplace(t)
    d.type_index[key] = idx
    return idx
}

def private int_type(var d : Dumper; w : int; is_signed : bool; spell : string) : int {
    var t = CirType(k = "int", w = w, is_signed = is_signed, spell = spell)
    return intern(d, "int:{w}:{is_signed}:{spell}", t)
}

// a parameter list split at its top-level commas; an unnamed record's location is one word,
// whatever parentheses its file's path holds
def private split_params(text : string) : array<string> {
    var out : array<string>
    peek_data(text) $(view) {
        var depth = 0
        var start = 0
        var idx = 0
        while (idx < length(view)) {
            let ch = view[idx]
            let location_end = opens_location(view, idx) ? location_close(view, idx) : -1
            if (location_end >= 0) {
                idx = location_end
            } elif (ch == '(') {
                depth++
            } elif (ch == ')') {
                depth--
            } elif (ch == ',' && depth == 0) {
                out |> push(strip(slice(view, start, idx)))
                start = idx + 1
            }
            idx++
        }
        let last = strip(slice(view, start, length(view)))
        if (!empty(last)) {
            out |> push(last)
        }
    }
    return <- out
}

// the C99 scalar spellings; -2 when `qt` is not one of them
def private scalar_from_qual(var d : Dumper; qt : string) : int {
    if (qt == "void") {
        var t = CirType(k = "void")
        return intern(d, "void", t)
    }
    if (qt == "int") {
        return int_type(d, d.tu.target.int_w, true, qt)
    }
    if (qt == "unsigned int" || qt == "unsigned") {
        return int_type(d, d.tu.target.int_w, false, "unsigned int")
    }
    if (qt == "char") {
        return int_type(d, 8, d.tu.target.char_signed, qt)
    }
    if (qt == "signed char") {
        return int_type(d, 8, true, qt)
    }
    if (qt == "unsigned char") {
        return int_type(d, 8, false, qt)
    }
    if (qt == "short") {
        return int_type(d, 16, true, qt)
    }
    if (qt == "unsigned short") {
        return int_type(d, 16, false, qt)
    }
    if (qt == "long") {
        return int_type(d, d.tu.target.long_w, true, qt)
    }
    if (qt == "unsigned long") {
        return int_type(d, d.tu.target.long_w, false, qt)
    }
    if (qt == "long long") {
        return int_type(d, d.tu.target.llong_w, true, qt)
    }
    if (qt == "unsigned long long") {
        return int_type(d, d.tu.target.llong_w, false, qt)
    }
    if (qt == "_Bool" || qt == "bool") {
        // clang spells `_Bool` as `bool` wherever `<stdbool.h>`'s macro is in scope (wasm3's
        // prototypes): one type, spelled `_Bool`
        return int_type(d, 8, false, "_Bool")
    }
    if (qt == "float") {
        var t = CirType(k = "float", w = 32, spell = qt)
        return intern(d, "float:32", t)
    }
    if (qt == "double" || qt == "long double") {
        var t = CirType(k = "float", w = 64, spell = qt)
        return intern(d, "float:64:{qt}", t)
    }
    return -2
}

// whether an array spelling has a dimension clang left as a size expression: it folds every
// constant dimension to its count, so `int[n]` is a variable-length array
def private has_variable_dimension(spelling : string) : bool {
    var inside = false
    for (ch in spelling) {
        if (ch == '[') {
            inside = true
        } elif (ch == ']') {
            inside = false
        } elif (inside && !is_number(ch) && ch != ' ') {
            return true
        }
    }
    return false
}

// an array dimension as clang spells it: the count, -1 for `[]`; -2 with the error set for a
// variable-length array's size expression
def private dimension_count(var d : Dumper; dim, qual : string; at : CirLoc) : int {
    if (empty(dim)) {
        return -1
    }
    if (has_variable_dimension("[{dim}]")) {
        fail(d, "`{qual}`: a variable-length array is not lowered (out of scope in v1)", at)
        return -2
    }
    return to_int(dim)
}

//! The type a clang `qualType` spelling names, interned; -1 with `error` set for a spelling
//! the dialect does not cover yet.
// clang appends function attributes to a type spelling; they carry no type
def private without_attributes(qual : string) : string {
    let parts <- split(qual, " __attribute__((")
    if (length(parts) == 1) {
        return qual
    }
    return join([for (idx, part in range(length(parts)), parts); idx == 0 ? part : (find(part, "))") < 0 ? "" : slice(part, find(part, "))") + 2))], "")
}

// `R (*)(params)`: the pointer-to-function spelling, with the parameter list in the last
// parentheses and the result before the ` (*)`
// `R (*)(P)` is a pointer to the function `R (P)`; `R (*[N])(P)` is an array of N of them
def private function_pointer(var d : Dumper; qt : string; at : CirLoc) : int {
    // clang writes `void *(*)(P)` with no space after a pointer return. A `(*` with a `(` before
    // it sits inside a parameter list: `void (void (*)(int), int)` is a function taking a
    // function pointer, not a pointer
    let star = find(qt, "(*")
    if (star <= 0 || !(qt |> ends_with(")")) || find(slice(qt, 0, star), "(") >= 0) {
        return -2
    }
    let close = find(qt, ")(")
    if (close < star) {
        return -2
    }
    // `(**)` is a pointer to the pointer, one level per extra star; a qualifier on the pointer
    // (`(* const)`, a member read through a const record; `(* volatile)`) changes nothing das spells
    let between = slice(qt, star + 2, close) |> replace("const", "") |> replace("volatile", "") |> replace(" ", "")
    let extra = length([for (ch in between); ch; where ch == '*'])
    let dims = slice(between, extra)
    if (!(between |> starts_with(repeat("*", extra))) || (!empty(dims) && !(dims |> starts_with("[")))) {
        return -2
    }
    let ret_text = strip(slice(qt, 0, star))
    let fn = type_from_qual(d, ret_text + " (" + slice(qt, close + 2), at)
    if (fn < 0) {
        return -1
    }
    var ptr = CirType(k = "ptr", to = fn)
    var p = intern(d, "ptr:{fn}", ptr)
    for (_level in range(extra)) {
        var outer = CirType(k = "ptr", to = p)
        p = intern(d, "ptr:{p}", outer)
    }
    if (empty(dims)) {
        return p
    }
    // the dimensions wrap the pointer, outermost first, as for any array
    let count = dimension_count(d, slice(dims, 1, find(dims, "]")), qt, at)
    if (count == -2) {
        return -1
    }
    let rest = slice(dims, find(dims, "]") + 1)
    let elem = empty(rest) ? p : type_from_qual(d, "{ret_text} (*{rest})({slice(qt, close + 2)}", at)
    if (elem < 0) {
        return -1
    }
    var arr = CirType(k = "array", elem = elem, count = count)
    return intern(d, "array:{elem}:{count}", arr)
}

// an unnamed record is spelled with its location in parentheses, which the text cuts would read
// as a declarator group: a spelling led by one is the record up to that location's `)` (a scoped
// one's scopes, `(anonymous struct)::`, carry no location), and the declarator after it applies to
// the record (`struct (unnamed at f:l:c) (*)[2]`, a pointer to its rows); -2 for a spelling naming
// one only inside a parameter list
def private unnamed_record_type(var d : Dumper; qual : string; at : CirLoc) : int {
    let bare = strip(qual |> replace("const ", "") |> replace("volatile ", ""))
    var open = -1
    for (opening in fixed_array("(unnamed ", "(anonymous ")) {
        let found = find(bare, opening)
        if (found >= 0 && (open < 0 || found < open)) {
            open = found
        }
    }
    var close = -1
    peek_data(bare) $(view) {
        close = location_close(view, open)
    }
    if (close < 0) {
        fail(d, "unsupported type spelling `{qual}`", at)
        return -1
    }
    let rec = tagged_type(d, slice(bare, 0, close + 1), at)
    if (rec < 0) {
        return rec
    }
    let decl = strip(slice(bare, close + 1))
    if (has_variable_dimension(decl)) {
        fail(d, "`{qual}`: a variable-length array is not lowered (out of scope in v1)", at)
        return -1
    }
    return empty(decl) ? rec : applied_declarator(d, rec, decl, at)
}

// `R (P, ...)`: the return type before the paren, the parameters split at the top level
def private function_type(var d : Dumper; qt : string; paren : int; at : CirLoc) : int {
    let ret = type_from_qual(d, strip(slice(qt, 0, paren)), at)
    if (ret < 0) {
        return -1
    }
    return function_returning(d, ret, strip(slice(qt, paren + 1, length(qt) - 1)), at)
}

// the function type returning `ret` whose parameter list, without its parentheses, is `inside`
def private function_returning(var d : Dumper; ret : int; inside : string; at : CirLoc) : int {
    var params : array<int>
    var variadic = false
    if (inside != "void" && !empty(inside)) {
        let pieces <- split_params(inside)
        params |> reserve(length(pieces))
        for (p in pieces) {
            if (p == "...") {
                variadic = true
                continue
            }
            let pt = type_from_qual(d, p, at)
            if (pt < 0) {
                return -1
            }
            params |> push(pt)
        }
    }
    let key = "func:{ret}:" + join([for (p in params); "{p}"], ",") + ":{variadic}"
    var t = CirType(k = "func", ret = ret, variadic = variadic)
    t.params <- params
    return intern(d, key, t)
}

// the index of the `)` that ends the location `(unnamed at <file>:<line>:<col>)` opening at `open`
// of `view`: the first `)` after a `:<line>:<col>`, whatever parentheses the file's path holds; -1
// when the text ends first
def private location_close(view : array<uint8>#; open : int) : int {
    for (idx in range(open + 1, length(view))) {
        if (view[idx] == uint8(')') && ends_line_column(view, open, idx)) {
            return idx
        }
    }
    return -1
}

// whether `:<digits>:<digits>` ends just before index `close` of `view`, after index `open`
def private ends_line_column(view : array<uint8>#; open, close : int) : bool {
    var pos = close - 1
    for (_ in range(2)) {
        let last = pos
        while (pos > open && is_number(int(view[pos]))) {
            pos--
        }
        if (pos == last || view[pos] != uint8(':')) {
            return false
        }
        pos--
    }
    return true
}

// type spelling `spelling` with the file of each unnamed record's or enum's location `(unnamed at
// <file>:<line>:<col>)`, `(anonymous at ...)`, named as the converter reads it (`clang_name`)
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#file-macro")]
def private clang_spelling(names : ClangNames; spelling : string) : string {
    var parts : array<string>
    var from = 0
    peek_data(spelling) $(view) {
        for (idx in range(length(view))) {
            continue if (idx < from || !opens_location(view, idx))
            // past `(unnamed at ` or `(anonymous at `
            let file = idx + (view[idx + 1] == uint8('u') ? 9 : 11) + 3
            let close = location_close(view, idx)
            continue if (close < 0)
            // the `:<line>:<col>` before the `)`
            var tail = close - 1
            for (_ in range(2)) {
                while (tail > file && view[tail] != uint8(':')) {
                    tail--
                }
                tail--
            }
            tail++
            continue if (tail <= file)
            parts |> push(slice(view, from, file))
            parts |> push(clang_name(names, slice(view, file, tail)))
            from = tail
        }
        parts |> push(slice(view, from, length(view)))
    }
    return join(parts, "")
}

// whether an unnamed record's location `(unnamed at <file>:<line>:<col>)` or `(anonymous at ...)`
// opens at index `idx` of `view`
def private opens_location(view : array<uint8>#; idx : int) : bool {
    for (opening in fixed_array("(unnamed ", "(anonymous ")) {
        if (idx + length(opening) <= length(view) && slice(view, idx, idx + length(opening)) == opening) {
            return true
        }
    }
    return false
}

// the index of the `)` closing the `(` at `open` of `view` (the `]` of a `[`, which never nests
// in a spelling), -1 when the text ends first; an unnamed record's location closes by its
// `:<line>:<col>)`, whatever parentheses its file's path holds
def private closing_paren(view : array<uint8>#; open : int) : int {
    var depth = 0
    var idx = open
    while (idx < length(view)) {
        if (opens_location(view, idx)) {
            let close = location_close(view, idx)
            if (close < 0 || depth == 0) {
                return close
            }
            idx = close
        } elif (view[idx] == uint8('(') || view[idx] == uint8('[')) {
            depth++
        } elif (view[idx] == uint8(')') || view[idx] == uint8(']')) {
            depth--
            if (depth == 0) {
                return idx
            }
        }
        idx++
    }
    return -1
}

// `B (D)S`, a declarator group the shapes `function_pointer` reads do not cover: `int (*const)`
// (a parenthesized pointer, clang's `ParenType`), `int (*(int, int))(int, int)` (a function
// returning a function pointer), `int (*(void))[3]` (one returning a pointer to an array). The
// group is the first parenthesis whose text starts with `*`, as a parameter list never does; -2
// for a spelling with none and for `T (*)[N]`, the row pointer `type_from_qual` cuts by text
def private declarator_group(var d : Dumper; qt : string; at : CirLoc) : int {
    let open = find(qt, "(*")
    if (open <= 0 || find(slice(qt, 0, open), "(") >= 0 || (find(qt, "(*)") == open && !(qt |> ends_with(")")))) {
        return -2
    }
    let base = type_from_qual(d, strip(slice(qt, 0, open)), at)
    return base < 0 ? -1 : applied_declarator(d, base, slice(qt, open), at)
}

// the type an abstract declarator gives `base`, C's inside-out reading: its leading `*`s (and
// their qualifiers) point at `base`, its trailing `[N]` and `(P)` suffixes wrap that from the
// last one in, and a group the suffixes follow is the declarator of the result
def private applied_declarator(var d : Dumper; base : int; decl : string; at : CirLoc) : int {
    var stars = 0
    var group = ""
    var inscope suffixes : array<string>
    var ok = true
    peek_data(decl) $(view) {
        let n = length(view)
        var pos = 0
        while (pos < n) {
            if (view[pos] == uint8('*')) {
                stars++
                pos++
            } elif (view[pos] == uint8(' ')) {
                pos++
            } else {
                var word = 0
                for (q in ["const", "volatile", "restrict"]) {
                    if (word == 0 && pos + length(q) <= n && slice(view, pos, pos + length(q)) == q) {
                        word = length(q)
                    }
                }
                break if (word == 0)
                pos += word
            }
        }
        if (pos + 1 < n && view[pos] == uint8('(') && view[pos + 1] == uint8('*')) {
            let close = closing_paren(view, pos)
            ok = close > pos
            group = ok ? slice(view, pos + 1, close) : ""
            pos = ok ? close + 1 : n
        }
        while (pos < n && ok) {
            let close = view[pos] == uint8('(') || view[pos] == uint8('[') ? closing_paren(view, pos) : -1
            ok = close > pos
            if (ok) {
                suffixes |> push(slice(view, pos, close + 1))
                pos = close + 1
            }
        }
    }
    if (!ok) {
        fail(d, "unsupported type spelling `{decl}`", at)
        return -1
    }
    var t = base
    for (_level in range(stars)) {
        t = pointer_to(d, t)
    }
    for (idx in range(length(suffixes))) {
        let suffix = suffixes[length(suffixes) - 1 - idx]
        let inside = strip(slice(suffix, 1, length(suffix) - 1))
        if (suffix |> starts_with("[")) {
            let count = dimension_count(d, inside, decl, at)
            if (count == -2) {
                return -1
            }
            var arr = CirType(k = "array", elem = t, count = count)
            t = intern(d, "array:{t}:{count}", arr)
        } else {
            t = function_returning(d, t, inside, at)
        }
        if (t < 0) {
            return -1
        }
    }
    return empty(group) ? t : applied_declarator(d, t, group, at)
}

// an opaque record of this repository's (`ARCHITECTURE.md` section 2): one field of type
// `field_t`, at clang's size and alignment, interned under its name, marked when it is the
// target's builtin `va_list` or glibc's `jmp_buf`
def private opaque_record(var d : Dumper; name : string; va_list : bool; size, align : int; field_name : string; field_t : int) : int {
    var rec = CirType(k = "struct", name = name, builtin_va_list = va_list, builtin_jmp_buf = !va_list && name == JMP_BUF, size = size, align = align)
    var field = CirField(name = field_name, t = field_t)
    rec.fields |> emplace(field)
    return intern(d, "record:{name}", rec)
}

def private pointer_to(var d : Dumper; to : int) : int {
    var p = CirType(k = "ptr", to = to)
    return intern(d, "ptr:{to}", p)
}

// glibc spells `jmp_buf` as `struct __jmp_buf_tag[1]`: it and the tag alone are the one opaque
// `jmp_buf` record, which the lowering fills with its own protocol (docs/lowering-examples.md
// "setjmp / longjmp"); a spelling built over them (a pointer, an array, a function) is read as
// any other, down to them
def private jmp_buf_type(var d : Dumper) : int => opaque_record(d, "jmp_buf", false, 4, 4, "val", int_type(d, 32, true, "int"))

// the name of clang's own `va_list` declaration, implicit in every unit; the headers' `va_list`
// and `__gnuc_va_list` are typedefs over it
let VA_BUILTIN = "__builtin_va_list"

// whether typedef declaration `decl` reaches clang's implicit `__builtin_va_list` through its
// chain of typedefs: the declaration, not the name, decides, so a program's own
// `typedef char *va_list` is none
def private typedef_reaches_va(decl : CXCursor) : bool {
    var at = decl
    for (_depth in range(64)) {
        if (clang_getCursorKind(at) != CXCursorKind.TypedefDecl) {
            return false
        }
        if (string(clang_getCursorSpelling(at)) == VA_BUILTIN) {
            var file : CXFile
            var line, column, offset : uint
            clang_getFileLocation(clang_getCursorLocation(at), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
            return file == null
        }
        var under = clang_getTypedefDeclUnderlyingType(at)
        if (under.kind == CXTypeKind.Elaborated) {
            under = clang_Type_getNamedType(under)
        }
        if (under.kind != CXTypeKind.Typedef) {
            return false
        }
        at = clang_getTypeDeclaration(under)
    }
    return false
}

// a libclang type as a `va_list` sees it: none, exactly one, or one inside a pointer or array
let VA_NONE = 0

let VA_EXACT = 1

let VA_INSIDE = 2

def private type_holds_va(t : CXType) : int {
    var at = t
    var depth = 0
    while (depth < 64) {
        if (at.kind == CXTypeKind.Elaborated) {
            at = clang_Type_getNamedType(at)
        }
        if (at.kind == CXTypeKind.Typedef) {
            var decl = clang_getTypeDeclaration(at)
            if (typedef_reaches_va(decl)) {
                return depth == 0 ? VA_EXACT : VA_INSIDE
            }
            at = clang_getTypedefDeclUnderlyingType(decl)
        } elif (at.kind == CXTypeKind.Pointer) {
            at = clang_getPointeeType(at)
            depth++
        } elif (at.kind == CXTypeKind.ConstantArray || at.kind == CXTypeKind.IncompleteArray) {
            at = clang_getArrayElementType(at)
            depth++
        } else {
            return VA_NONE
        }
    }
    return VA_NONE
}

// what the words of a spelling with no declaration to follow (a function type's parameters, a
// pointer's pointee) say of a `va_list`: linux's `struct __va_list_tag` is one; a typedef name
// is one when every typedef of that name reaches the builtin, and undecidable when some do and
// some do not (`VA_AMBIGUOUS`); `struct va_list` is a C record of that tag
let VA_AMBIGUOUS = 3

def private va_word(d : Dumper; qual : string) : int {
    if (find(qual, "__va_list_tag") >= 0) {
        return VA_EXACT
    }
    let words <- split_by_chars(qual, " *&()[],")
    for (idx, word in range(length(words)), words) {
        let tagged = idx > 0 && (words[idx - 1] == "struct" || words[idx - 1] == "union" || words[idx - 1] == "enum")
        if (!tagged && (key_exists(d.va_names, word) || word == VA_BUILTIN)) {
            return key_exists(d.other_names, word) ? VA_AMBIGUOUS : VA_EXACT
        }
    }
    return VA_NONE
}

// the JSON ids of the typedef declarations that reach clang's implicit `__builtin_va_list`, in
// tree order, so a typedef's own chain is known before the typedefs over it
def private collect_va_ids(var d : Dumper; js : JsonValue?) {
    if (node_kind(js) == "TypedefDecl") {
        let root = (js?["isImplicit"] ?? false) && (js?["name"] ?? "") == VA_BUILTIN
        if (root || key_exists(d.va_ids, js?["type"]?["typeAliasDeclId"] ?? "")) {
            d.va_ids |> insert(js?["id"] ?? "")
        }
    }
    for (idx in range(child_count(js))) {
        collect_va_ids(d, (js?["inner"] as _array)[idx])
    }
}

// the typedef names of spelling `qual` that can set its alignment, a tag's name left out: none
// behind a pointer, whose alignment is the pointer's
def private aligning_words(qual : string) : array<string> {
    if (find(qual, "*") >= 0) {
        return <- array<string>()
    }
    let words <- split_by_chars(qual, " &()[],")
    return <- [for (idx, word in range(length(words)), words); word; where !(idx > 0 && (words[idx - 1] == "struct" || words[idx - 1] == "union" || words[idx - 1] == "enum"))]
}

// the calling conventions clang spells as a type attribute: das has one convention, so a function
// type keeps its result and parameters and drops the attribute
let CALLING_CONVENTIONS <- {"cdecl", "stdcall", "fastcall", "thiscall", "vectorcall", "pascal", "regcall", "ms_abi", "sysv_abi", "preserve_none", "preserve_most", "preserve_all", "swiftcall", "swiftasynccall"}

// the calling convention `qual` opens with as `__attribute__((cc)) `, "" for none
def private leading_convention(qual : string) : string {
    if (!(qual |> starts_with("__attribute__(("))) {
        return ""
    }
    let close = find(qual, ")) ")
    let name = close < 0 ? "" : slice(qual, length("__attribute__(("), close)
    return key_exists(CALLING_CONVENTIONS, name) ? name : ""
}

// the macro names a `MacroQualifiedType` spells over a calling convention (`convention_macros`)
def private collect_convention_macros(var d : Dumper; js : JsonValue?) {
    if (node_kind(js) == "MacroQualifiedType" && child_count(js) > 0) {
        let under = (js?["inner"] as _array)[0]
        if (node_kind(under) == "AttributedType" && !empty(leading_convention(under?["type"]?["qualType"] ?? ""))) {
            d.convention_macros |> insert(js?["macroName"] ?? "")
        }
    }
    for (idx in range(child_count(js))) {
        collect_convention_macros(d, (js?["inner"] as _array)[idx])
    }
}

// `qual` without the calling conventions clang spells before a function type's result: a macro
// over one (`vectorcall m3ret_t (int *, int)`) or the attribute itself
def private without_conventions(d : Dumper; qual : string) : string {
    let cc = leading_convention(qual)
    var bare = empty(cc) ? qual : slice(qual, length("__attribute__(({cc})) "))
    for (name in keys(d.convention_macros)) {
        bare = slice(replace(" {bare}", " {name} ", " ") |> replace("({name} ", "("), 1)
    }
    return bare
}

// the alignment an aligned typedef the type nodes under `js` name as an array's element gives, the
// largest; -1 for none, a pointer's pointee left out
def private aligned_element(d : Dumper; js : JsonValue?) : int {
    var found = -1
    for (idx in range(child_count(js))) {
        let kid = (js?["inner"] as _array)[idx]
        let kind = node_kind(kid)
        if (kind == "TypedefType" && key_exists(d.aligned_ids, kid?["decl"]?["id"] ?? "")) {
            found = max(found, d.aligned_ids?[kid?["decl"]?["id"] ?? ""] ?? 0)
        } elif (kind |> ends_with("ArrayType") || kind == "ElaboratedType" || kind == "QualType" || kind == "ParenType") {
            found = max(found, aligned_element(d, kid))
        }
    }
    return found
}

// the typedef declarations whose type an `aligned` attribute sets (`aligned_ids`), in tree order,
// so a typedef's own chain is known before the typedefs over it: a typedef's own attribute (the
// largest, when it has several) gives clang's alignment, even one below the type's, and a typedef
// over an aligned one without its own takes that one's
def private collect_aligned_typedefs(var d : Dumper; js : JsonValue?) {
    if (node_kind(js) == "TypedefDecl") {
        var own = -1
        for (idx in range(child_count(js))) {
            let kid = (js?["inner"] as _array)[idx]
            if (node_kind(kid) == "AlignedAttr") {
                // a bare `aligned` is the target's largest, 16 (`gnu_aligned_value`)
                let bare = child_count(kid) == 0 || !is_present((kid?["inner"] as _array)[0]?["kind"])
                let value = bare ? "16" : (kid?["inner"] as _array)[0]?["value"] ?? ""
                own = max(own, empty(value) ? 0 : to_int(value))
            }
        }
        let under = js?["type"]?["typeAliasDeclId"] ?? ""
        if (own < 0 && key_exists(d.aligned_ids, under)) {
            own = d.aligned_ids?[under] ?? 0
        }
        if (own < 0) {
            own = aligned_element(d, js)
        }
        if (own < 0) {
            for (word in aligning_words(js?["type"]?["qualType"] ?? "")) {
                if (key_exists(d.aligned_names, word)) {
                    own = 0
                }
            }
        }
        if (own >= 0) {
            let name = js?["name"] ?? ""
            d.aligned_ids[js?["id"] ?? ""] = own
            d.aligned_names[name] = key_exists(d.aligned_names, name) && (d.aligned_names?[name] ?? 0) != own ? 0 : own
        }
    }
    for (idx in range(child_count(js))) {
        collect_aligned_typedefs(d, (js?["inner"] as _array)[idx])
    }
}

// a C `va_list` is the one opaque record `va_list` of clang's size and alignment (24 and 8 on
// linux, where it is `struct __va_list_tag[1]`; 8 and 8 on msvc, where it is a `char *`), which
// the lowering spells as the runtime's cursor; linux's decay and parameter, `struct
// __va_list_tag *`, is a pointer to it. A function type naming one in its parameters goes
// through the usual parse; a pointer to one or an array of them fails closed.
def private va_list_type(var d : Dumper; qual : string; at : CirLoc) : int {
    var bare = unqualified(qual)
    if (bare |> ends_with(")")) {
        return NOT_SPECIAL
    }
    if (bare |> ends_with(" &")) {
        // msvc's builtins take the list by reference
        bare = slice(bare, 0, length(bare) - 2)
    }
    let words = is_msvc(d.tu.target) ? 1 : 3
    var words_array = CirType(k = "array", elem = int_type(d, 64, false, "unsigned long long"), count = words)
    let words_t = intern(d, "array:{words_array.elem}:{words}", words_array)
    let r = opaque_record(d, "va_list", true, 8 * words, 8, "words", words_t)
    if (key_exists(d.va_names, bare) || bare == VA_BUILTIN || bare == "struct __va_list_tag[1]") {
        return r
    }
    if (bare == "struct __va_list_tag *") {
        return pointer_to(d, r)
    }
    if (find(bare, "*") >= 0 || find(bare, "[") >= 0) {
        fail(d, "`{qual}`: a pointer to a `va_list` or an array of them is not lowered yet", at)
    } else {
        fail(d, "`{qual}`: a spelling of `va_list` the dumper does not know", at)
    }
    return -1
}

// the result of a spelling reader that does not take the spelling, so the next one may
let NOT_SPECIAL = -2

// the spellings that are not C types: a `va_list`, glibc's `jmp_buf`, a builtin's prototype-less function
// type (read only through its decay, since the emitter resolves the callee by name), and an
// unnamed record, whose location in parentheses the attribute stripping would eat; -2 for a
// spelling that is none of these
def private special_type(var d : Dumper; qual : string; at : CirLoc) : int {
    let va_kind = va_word(d, qual)
    if (va_kind == VA_AMBIGUOUS && !(unqualified(qual) |> ends_with(")"))) {
        fail(d, "`{qual}`: a typedef name that is a `va_list` in one scope and another type in another, reached without its declaration; not lowered yet", at)
        return -1
    }
    if (va_kind != VA_NONE) {
        let va = va_list_type(d, qual, at)
        if (va != NOT_SPECIAL) {
            return va
        }
    }
    let bare = unqualified(qual)
    if (bare == "struct __jmp_buf_tag" || bare == "struct __jmp_buf_tag[1]") {
        return jmp_buf_type(d)
    }
    if (qual == "<builtin fn type>") {
        var void_t = CirType(k = "void")
        var t = CirType(k = "func", ret = intern(d, "void", void_t), variadic = true)
        return intern(d, "func:builtin", t)
    }
    if (find(qual, "(unnamed ") >= 0 || find(qual, "(anonymous ") >= 0) {
        return unnamed_record_type(d, qual, at)
    }
    return -2
}

// spelling `qual` with each `typeof (...)` in it replaced by the type libclang resolves it to
// (`register_typeof`, in a type operand `register_typeof_operands`), or the whole spelling's
// canonical one where the places that spell it whole name one type; "" with the error set for one
// libclang resolves to no one type
def private without_typeof(var d : Dumper; qual : string; at : CirLoc) : string {
    if (find(qual, TYPEOF) < 0) {
        return qual
    }
    let whole = d.type_operand ? "" : (d.typeof_spellings?[qual] ?? "")
    if (!empty(whole)) {
        return whole
    }
    // clang spells a `typeof` of a type name `typeof(T)`, of an expression `typeof (e)`: in a type
    // operand the first is its type name read where the walk stands, each second libclang's type
    // of its operand there, in source order
    let site_operands = d.typeof_operands?[d.operand_site] ?? ""
    let operands <- !empty(site_operands) && site_operands != "?" ? split(site_operands, "\n") : array<string>()
    var resolved = ""
    peek_data(qual) $(view) {
        let leaves <- typeof_leaves(view)
        let of_names <- [for (leaf_at in leaves); view[leaf_at.x + length(TYPEOF)] == uint8('(')]
        let by_operand = d.type_operand && site_operands != "?" && length(operands) == length([for (named in of_names); named; where !named])
        var parts : array<string>
        parts |> reserve(2 * length(leaves) + 1)
        var done = 0
        var operand_idx = 0
        for (leaf_at, of_name in leaves, of_names) {
            let leaf = slice(view, leaf_at.x, leaf_at.y + 1)
            var canonical = d.type_operand ? "" : (d.typeof_spellings?[leaf] ?? "")
            if (by_operand && of_name) {
                canonical = strip(slice(view, leaf_at.x + length(TYPEOF) + 1, leaf_at.y))
            } elif (by_operand) {
                canonical = operands[operand_idx]
                operand_idx++
            }
            if (empty(canonical) && d.type_operand) {
                fail(d, "`{qual}`: a `typeof` in the operand of `sizeof`, `_Alignof` or `va_arg` libclang reads no type of is not lowered yet", at)
                return
            }
            if (empty(canonical)) {
                fail(d, "`{leaf}`: a `typeof` libclang resolves to no one type (two of this spelling name different types, or no declaration or cast spells it) is not lowered yet", at)
                return
            }
            if (leaf_at.x == 0 && leaf_at.y + 1 == length(view)) {
                resolved = canonical
                return
            }
            parts |> push(slice(view, done, leaf_at.x))
            // under a declarator the type stands as a name, which a function's or an array's
            // spelling cannot (`int[3] *`): a name of the dump's own, read through its canonical
            // spelling
            parts |> push(typeof_name(d, canonical))
            done = leaf_at.y + 1
        }
        parts |> push(slice(view, done, length(view)))
        resolved = join(parts, "")
    }
    return resolved
}

// the outermost `typeof (...)`s of a type spelling, each its first and last character
def private typeof_leaves(view : array<uint8>#) : array<int2> {
    var leaves : array<int2>
    var from = find_bytes(view, TYPEOF, 0)
    while (from >= 0) {
        let after = from + length(TYPEOF)
        let open = after < length(view) && view[after] == uint8(' ') ? after + 1 : after
        let in_name = from > 0 && (is_alpha(int(view[from - 1])) || is_number(int(view[from - 1])) || view[from - 1] == uint8('_'))
        let close = !in_name && open < length(view) && view[open] == uint8('(') ? closing_paren(view, open) : -1
        if (close < 0) {
            // a name that holds the word (`typeof_unqual`, `my_typeof_t`)
            from = find_bytes(view, TYPEOF, after)
            continue
        }
        leaves |> push(int2(from, close))
        from = find_bytes(view, TYPEOF, close + 1)
    }
    return <- leaves
}

// the position of `word` in `view` at or after `start`, -1 for none
def private find_bytes(view : array<uint8>#; word : string; start : int) : int {
    var found = -1
    peek_data(word) $(letters) {
        let n = length(letters)
        for (idx in range(start, length(view) - n + 1)) {
            var hit = true
            for (k in range(n)) {
                if (view[idx + k] != letters[k]) {
                    hit = false
                    break
                }
            }
            if (hit) {
                found = idx
                return
            }
        }
    }
    return found
}

// the typedef-like name the dump gives canonical type spelling `canonical` under a declarator
def private typeof_name(var d : Dumper; canonical : string) : string {
    let known = d.typeof_names?[canonical] ?? ""
    if (!empty(known)) {
        return known
    }
    let name = "__c2das_typeof_{length(d.typeof_names)}"
    d.typeof_names[canonical] = name
    d.typedef_spellings[name] = canonical
    return name
}

def type_from_qual(var d : Dumper; spelled : string; at : CirLoc) : int {
    let qual = without_typeof(d, spelled, at)
    return empty(qual) ? -1 : type_from_text(d, qual, at)
}

// the type of spelling `qual`, which holds no `typeof`
def private type_from_text(var d : Dumper; qual : string; at : CirLoc) : int {
    let special = special_type(d, qual, at)
    if (special != -2) {
        return special
    }
    let qt = unqualified(without_attributes(without_conventions(d, qual)))
    let scalar = scalar_from_qual(d, qt)
    if (scalar != -2) {
        return scalar
    }
    // a group goes before the paths below, which cut a spelling's trailing `[N]` by text
    let fn_ptr = function_pointer(d, qt, at)
    let grouped = fn_ptr != -2 ? fn_ptr : declarator_group(d, qt, at)
    if (grouped != -2) {
        return grouped
    }
    if (qt |> ends_with("*")) {
        let to = type_from_qual(d, slice(qt, 0, length(qt) - 1), at)
        if (to < 0) {
            return -1
        }
        var t = CirType(k = "ptr", to = to)
        return intern(d, "ptr:{to}", t)
    }
    // a pointer to an array, `T (*)[N]`: the pointee is the array `T[N]`
    let row = find(qt, "(*)")
    if (row > 0 && qt |> ends_with("]")) {
        let to = type_from_qual(d, strip(slice(qt, 0, row)) + slice(qt, row + 3), at)
        if (to < 0) {
            return -1
        }
        var t = CirType(k = "ptr", to = to)
        return intern(d, "ptr:{to}", t)
    }
    // `T[2][3]` is two arrays of `T[3]`: the first dimension is the outer one
    if (qt |> ends_with("]")) {
        let open = find(qt, "[")
        let close = find(qt, "]")
        if (open > 0 && close > open) {
            let elem = type_from_qual(d, strip(slice(qt, 0, open)) + slice(qt, close + 1), at)
            if (elem < 0) {
                return -1
            }
            let count = dimension_count(d, strip(slice(qt, open + 1, close)), qual, at)
            if (count == -2) {
                return -1
            }
            var t = CirType(k = "array", elem = elem, count = count)
            return intern(d, "array:{elem}:{count}", t)
        }
    }
    // `R (P, ...)`, and `R *(P)` when the return type is a pointer: clang puts no space
    // after a `*`
    let paren = find(qt, "(")
    if (paren > 0 && qt |> ends_with(")")) {
        return function_type(d, qt, paren, at)
    }
    let tagged = tagged_type(d, qt, at)
    if (tagged != -2) {
        return tagged
    }
    // the dump desugars only the top level of a spelling: a typedef name inside `P_t *` or
    // `P_t (P_t, int)` resolves through libclang's canonical spelling of the typedef
    let canonical = typedef_canonical(d, qt)
    if (!empty(canonical) && canonical != qt) {
        return type_from_qual(d, canonical, at)
    }
    // clang's implicit builtin typedefs (`__size_t` in a builtin's prototype) have no
    // cursor: they are the pointer-wide integers of the dialect
    let pointer_wide = d.tu.target.long_w == d.tu.target.ptr_w ? "long" : "long long"
    if (qt == "__size_t" || qt == "__uintptr_t") {
        return type_from_qual(d, "unsigned {pointer_wide}", at)
    }
    if (qt == "__ssize_t" || qt == "__ptrdiff_t" || qt == "__intptr_t") {
        return type_from_qual(d, pointer_wide, at)
    }
    fail(d, "unsupported type spelling `{qt}`", at)
    return -1
}

// libclang's canonical spelling of typedef name `name` where the walk stands: a shared name is
// the innermost block's declaration the walk has passed, else the file-scope one; "" for no
// typedef
def private typedef_canonical(d : Dumper; name : string) : string {
    if (key_exists(d.shared_typedefs, name)) {
        for (depth in range(length(d.tag_scopes) - d.tag_floor)) {
            let bound = d.tag_scopes[length(d.tag_scopes) - 1 - depth]?["typedef {name}"] ?? -1
            if (bound >= 0) {
                return d.block_typedefs[bound]
            }
        }
    }
    return d.typedef_spellings?[name] ?? ""
}

// a `struct`, `union` or `enum` spelling to its type; -2 for a spelling with no such tag
def private tagged_type(var d : Dumper; qt : string; at : CirLoc) : int {
    if (qt |> starts_with("struct ") || qt |> starts_with("union ")) {
        // the dump scopes an anonymous member's record by its owner too (`union S::(anonymous
        // at f:l:c)`), and libclang's records are keyed unscoped
        let spelling = scoped_record(d, unscoped_spelling(qt), at)
        return empty(spelling) ? -1 : record_type(d, spelling, at)
    }
    if (qt |> starts_with("enum ")) {
        let spelling = scoped_record(d, unscoped_spelling(qt), at)
        return empty(spelling) ? -1 : enum_type(d, spelling, at)
    }
    return -2
}

// the record of tag `spelling` that libclang gives the type of the expression the dump reads, by
// its site and ordinal where both walks count the site alike; -1 elsewhere
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#shared-tags")]
def private site_record(d : Dumper; spelling : string) : int {
    let at_node = d.expr_sites?[d.expr_node] ?? (site = "", ordinal = -1)
    if (at_node.ordinal < 0 || (d.expr_counts?[at_node.site] ?? 0) != (d.expr_dump_counts?[at_node.site] ?? 0)) {
        return -1
    }
    return d.expr_site_records?["{at_node.site}#{at_node.ordinal}"]?[spelling] ?? -1
}

// the record a dump spelling names where the walk stands: a tag defined more than once is the
// innermost block's definition the walk has passed, else the file-scope one; "" with the error
// set for a tag only blocks define, named outside them (C's new incomplete type)
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#shared-tags")]
def private scoped_record(var d : Dumper; spelling : string; at : CirLoc) : string {
    if (!key_exists(d.shared_tags, spelling)) {
        return spelling
    }
    if (d.member_record >= 0 && d.records[d.member_record].c_spelling == spelling) {
        // a member's type is the record its declaration names, which one macro expansion can
        // spell as another record of the expansion
        return d.records[d.member_record].spelling
    }
    if (!empty(d.expr_key)) {
        // an expression's record is libclang's note at its first token, never the scopes', or
        // where the token's expressions name two of the tag's definitions, the expression's own
        var named = d.expr_records?[d.expr_key]?[spelling] ?? -2
        if (named == -1) {
            named = site_record(d, spelling)
        }
        if (named < 0) {
            fail(d, named == -1 ? "`{spelling}` names two of its definitions in one expression; not lowered yet" : "`{spelling}`: libclang names no record of this expression's type at its first token, while the file defines the tag more than once; not lowered yet", at)
            return ""
        }
        return tag_spelling(d, spelling, named)
    }
    let operand = empty(d.operand_key) ? -1 : (d.operand_records?[d.operand_key]?[spelling] ?? -1)
    if (operand >= 0) {
        // a `sizeof`'s type operand names libclang's record, which a definition later in its
        // statement does not hide
        return tag_spelling(d, spelling, operand)
    }
    let declared = empty(d.decl_key) ? -1 : (d.decl_records?[d.decl_key]?[spelling] ?? -1)
    if (declared >= 0) {
        // a block variable's type is libclang's record, which a `typeof`'s statement expression
        // can define in a block that has ended
        return tag_spelling(d, spelling, declared)
    }
    for (depth in range(length(d.tag_scopes) - d.tag_floor)) {
        let ridx = d.tag_scopes[length(d.tag_scopes) - 1 - depth]?[spelling] ?? -1
        if (ridx >= 0) {
            return tag_spelling(d, spelling, ridx)
        }
    }
    let ridx = d.file_record_by_tag?[spelling] ?? -1
    if (ridx < 0) {
        fail(d, "`{spelling}` names no definition in scope here, while blocks define it more than once; not lowered yet", at)
        return ""
    }
    return tag_spelling(d, spelling, ridx)
}

// the spelling of definition `idx` of tag `tag`: an enum's (`enum E`) or a record's
def private tag_spelling(d : Dumper; tag : string; idx : int) : string => tag |> starts_with("enum ") ? d.enums[idx].spelling : d.records[idx].spelling

// clang spells an unnamed tag by its location, `(unnamed at f:l:c)`
def private is_unnamed_tag(tag : string) : bool => tag |> starts_with("(")

// a record type: its own slot first so a self-referential pointer field finds it, then the
// fields interned depth-first; a record libclang never saw defined stays incomplete (size -1)
def private record_type(var d : Dumper; qt : string; at : CirLoc) : int {
    let key = "record:{qt}"
    let known = d.type_index?[key] ?? -1
    if (known >= 0) {
        return known
    }
    let is_union = qt |> starts_with("union ")
    let tag = slice(qt, is_union ? 6 : 7)
    let ridx = d.record_by_spelling?[qt] ?? -1
    var t = CirType(k = is_union ? "union" : "struct", name = is_unnamed_tag(tag) ? "" : tag, spell = clang_spelling(d.clang_names, qt), size = -1, align = -1)
    if (ridx >= 0) {
        t.size = int(d.records[ridx].size)
        t.align = int(d.records[ridx].align)
    }
    let idx = intern(d, key, t)
    if (ridx < 0) {
        return idx
    }
    var fields : array<CirField>
    fields |> reserve(length(d.records[ridx].fields))
    // a file-scope record's fields name file-scope tags, whichever block first reaches it
    // and no expression's note reaches them
    let floor = d.tag_floor
    let expr_key = d.expr_key
    let decl_key = d.decl_key
    let operand_key = d.operand_key
    d.expr_key = ""
    d.decl_key = ""
    d.operand_key = ""
    if (!d.records[ridx].block_scope) {
        d.tag_floor = length(d.tag_scopes)
    }
    var ok = true
    let member_record = d.member_record
    for (f in d.records[ridx].fields) {
        d.member_record = f.record
        let ft = type_from_qual(d, f.spelling, at)
        var fld = CirField(name = f.name, t = ft, off = int(f.bit_off / 8l), bit_off = int(f.bit_off), bit_w = f.bit_w, is_bitfield = f.is_bitfield)
        if (ft < 0 || !enum_dims(d, f.loc_key, ft, at, fld.dims)) {
            ok = false
            break
        }
        fields |> emplace(fld)
    }
    d.member_record = member_record
    d.tag_floor = floor
    d.expr_key = expr_key
    d.decl_key = decl_key
    d.operand_key = operand_key
    if (!ok) {
        return -1
    }
    d.tu.types[idx].fields <- fields
    d.tu.types[idx].packed = !natural_layout(d.tu, d.layout, idx)
    if (key_exists(d.anchored_at_use, ridx)) {
        // the walk meets no definition of this record: its anchor is its first use
        d.tu.decls |> push(new CirDecl(k = "record", name = d.tu.types[idx].name, c_name = d.tu.types[idx].name, t = idx, loc = at))
    }
    return idx
}

// an enum type from its definition's libclang entry: the C-IR's enum is the dialect's `int`
// wide, signed or not as clang chose, so an enum of another width fails closed
def private enum_type(var d : Dumper; qt : string; at : CirLoc) : int {
    let key = "enum:{qt}"
    let known = d.type_index?[key] ?? -1
    if (known >= 0) {
        return known
    }
    let eidx = d.enum_by_spelling?[qt] ?? -1
    if (eidx < 0) {
        fail(d, "`{qt}` has no definition in this file", at)
        return -1
    }
    if (d.enums[eidx].underlying_w != int64(d.tu.target.int_w)) {
        fail(d, "`{qt}` is {d.enums[eidx].underlying_w} bits wide; the C-IR's enum is the dialect's int of {d.tu.target.int_w}", at)
        return -1
    }
    let tag = slice(qt, length("enum "))
    var t = CirType(k = "enum", name = is_unnamed_tag(tag) ? "" : tag, spell = clang_spelling(d.clang_names, qt), is_signed = d.enums[eidx].underlying_signed)
    t.items := d.enums[eidx].items
    let idx = intern(d, key, t)
    if (key_exists(d.enums_at_use, eidx)) {
        // the walk meets no definition of this enum: its anchor is its first use
        d.tu.decls |> push(new CirDecl(k = "enumdef", name = t.name, c_name = t.name, t = idx, loc = at))
    }
    return idx
}

// the enum constants a declarator spells its array dimensions by, one slot per dimension of
// type `t`, outermost first; a dimension spelled otherwise, or by a constant whose value is
// not the count (two declarators of one macro expansion share a key), keeps an empty item.
// Nothing when no dimension names a constant; false with `error` set on an unresolved enum
def private enum_dims(var d : Dumper; key : string; t : int; at : CirLoc; var out : array<CirDim>) : bool {
    if (!key_exists(d.enum_dims_by_loc, key)) {
        return true
    }
    var level = t
    var named = false
    for (ref in d.enum_dims_by_loc[key]) {
        break if (d.tu.types[level].k != "array")
        var dim : CirDim
        if (is_constant(ref)) {
            let enum_t = ref_enum_type(d, ref, at)
            if (enum_t < 0) {
                return false
            }
            for (it in d.tu.types[enum_t].items) {
                if (it.name == ref.item && it.v == int64(d.tu.types[level].count)) {
                    dim = CirDim(enum_t = enum_t, item = ref.item)
                    named = true
                }
            }
        }
        out |> push(dim)
        level = d.tu.types[level].elem
    }
    if (!named) {
        out |> clear()
    }
    return true
}

// the index of record `rec`'s field `name`, or for an empty name its anonymous member whose
// record type is `t`; -1 when there is none or `rec` is no record
def private member_index(d : Dumper; rec : int; name : string; t : int) : int {
    if (rec < 0 || rec >= length(d.tu.types) || (d.tu.types[rec].k != "struct" && d.tu.types[rec].k != "union")) {
        return -1
    }
    for (idx, f in range(length(d.tu.types[rec].fields)), d.tu.types[rec].fields) {
        if (empty(name) ? empty(f.name) && !f.is_bitfield && f.t == t : f.name == name) {
            return idx
        }
    }
    return -1
}

// whether `spelled` holds, as a word, a typedef name two declarations give two types
def private names_shared_typedef(d : Dumper; spelled : string) : bool {
    if (empty(d.shared_typedefs)) {
        return false
    }
    var found = false
    peek_data(spelled) $(view) {
        var start = -1
        for (idx in range(length(view) + 1)) {
            let ch = idx < length(view) ? int(view[idx]) : ' '
            if (is_alnum(ch) || ch == '_') {
                start = start < 0 ? idx : start
            } elif (start >= 0) {
                found = found || key_exists(d.shared_typedefs, slice(view, start, idx))
                start = -1
            }
        }
    }
    return found
}

// the spelling of a JSON type: clang spells a typedef by its name and adds the resolved
// spelling beside it, which is the one read; a typedef whose declaration reaches the builtin is
// a `va_list`, which the msvc desugaring to `char *` loses, and a spelling with no declaration
// beside it (`va_list *`) is read by its words; where the resolved spelling names a shared
// typedef name, which a declaration in scope here may give another type, the type is the
// canonical spelling of the declaration the node names (`typedef_by_id`)
def private type_spelling(d : Dumper; type_js : JsonValue?) : string {
    let alias = type_js?["typeAliasDeclId"] ?? ""
    if (key_exists(d.va_ids, alias)) {
        return VA_BUILTIN
    }
    let named = type_js?["qualType"] ?? ""
    let desugared = type_js?["desugaredQualType"]
    let declared = d.typedef_by_id?[alias] ?? ""
    if (!empty(declared) && names_shared_typedef(d, desugared ?? "")) {
        // the desugared text spells a typedef name by its words, which another declaration of
        // the name in scope here would take
        return declared
    }
    if (!is_present(desugared) || (empty(alias) && va_word(d, named) != VA_NONE)) {
        return named
    }
    return desugared ?? named
}

// the type of a flexible array member's initializer list `js` (a GNU extension): clang completes
// the array to the count of its items, `struct S[2]`, over the member's element type `elem`. Never
// inlined: its locals would widen `node_type`'s frame, which stands under the recursive walk of
// every expression
[never_inline]
def private flexible_list_type(var d : Dumper; js : JsonValue?; at : CirLoc; elem : int) : int {
    let listed = type_from_qual(d, type_spelling(d, js?["type"]), at)
    return -1 if (listed < 0)
    let count = d.tu.types[listed].count
    var arr = CirType(k = "array", elem = elem, count = count)
    return intern(d, "array:{elem}:{count}", arr)
}

// an expression's type spelling naming a shared typedef anywhere (`T [2]` of the outer `T` in a
// block whose own `T` hides it) is libclang's canonical type of the expression, never the scope's
// reading of the name; a declaration's is the scope's. An expression's type spelling a `typeof`
// (`typeof (arr) **` of `&p`) is libclang's too, where the two walks number its site alike, else
// read by its spelling
def private node_type(var d : Dumper; js : JsonValue?; at : CirLoc) : int {
    if (d.list_type >= 0 && node_kind(js) == "InitListExpr") {
        // an initializer list is its object's type, where libclang's walk may number no list
        let object_t = d.list_type
        d.list_type = -1
        if (d.tu.types[object_t].k != "array" || d.tu.types[object_t].count >= 0) {
            return object_t
        }
        return flexible_list_type(d, js, at, d.tu.types[object_t].elem)
    }
    let spelling = type_spelling(d, js?["type"])
    let named = js?["type"]?["qualType"] ?? ""
    let by_name = !empty(d.expr_key) && names_shared_typedef(d, spelling)
    if (!is_present(js?["valueCategory"]) && find(named, TYPEOF) >= 0) {
        // a declaration's type spelling a `typeof` is libclang's canonical type of the declaration
        let declared = d.typeof_decls?["{node_key(d, js)}|{named}"] ?? ""
        if (!empty(declared)) {
            return type_from_qual(d, declared, at)
        }
    }
    if (!by_name && !(is_present(js?["valueCategory"]) && find(named, TYPEOF) >= 0)) {
        return type_from_qual(d, spelling, at)
    }
    let at_node = d.expr_sites?[js?["id"] ?? ""] ?? (site = "", ordinal = -1)
    let canonical = typed_canonical(d, at_node.site, at_node.ordinal)
    if (empty(canonical) && !by_name) {
        return type_from_qual(d, spelling, at)
    }
    if (empty(canonical)) {
        fail(d, "`{named}`: libclang gives no single type of this expression at its first token, while a typedef name in it is declared twice; not lowered yet", at)
        return -1
    }
    return type_from_qual(d, canonical, at)
}

// C qualifiers carry no meaning for the das type (docs/c-feature-matrix.md section 1)
def private unqualified(qual : string) : string {
    let spaced = qual |> replace("*const", "* const") |> replace("*volatile", "* volatile") |> replace("*restrict", "* restrict")
    return join([for (tok in split(spaced, " ")); tok; where !empty(tok) && tok != "const" && tok != "volatile" && tok != "restrict"], " ")
}

let UNARY_OPS <- {"-" => "neg", "+" => "plus", "!" => "not", "~" => "bnot", "&" => "addr", "*" => "deref"}

let BINARY_OPS <- {"+" => "add", "-" => "sub", "*" => "mul", "/" => "div", "%" => "rem", "<<" => "shl", ">>" => "shr", "<" => "lt", ">" => "gt", "<=" => "le", ">=" => "ge", "==" => "eq", "!=" => "ne", "&" => "band", "|" => "bor", "^" => "bxor", "&&" => "land", "||" => "lor"}

// the operators whose macro-body parentheses the C-IR keeps (`dump_expr_node`)
let private BIT_OPS <- {"shl", "shr", "band", "bor", "bxor"}
let COMPOUND_OPS <- {"+=" => "add", "-=" => "sub", "*=" => "mul", "/=" => "div", "%=" => "rem", "<<=" => "shl", ">>=" => "shr", "&=" => "band", "|=" => "bor", "^=" => "bxor"}

def private hex_digit(b : int) : int {
    if (is_number(b)) {
        return b - '0'
    }
    if (b >= 'a' && b <= 'f') {
        return b - 'a' + 10
    }
    if (b >= 'A' && b <= 'F') {
        return b - 'A' + 10
    }
    return -1
}

// one escape of a C string literal, starting at `idx` just past the backslash; returns the
// index past the escape, or -1 for a malformed one
def private decode_escape(view : array<uint8>#; start : int; var out : array<uint8>) : int {
    let n = length(view)
    if (start >= n) {
        return -1
    }
    var idx = start
    let e = int(view[idx])
    idx++
    let simple <- {'n' => 10, 't' => 9, 'r' => 13, 'a' => 7, 'b' => 8, 'f' => 12, 'v' => 11, 'e' => 27}
    let code = simple?[e] ?? -1
    if (code >= 0) {
        out |> push(uint8(code))
        return idx
    }
    if (e == 'x') {
        var v = 0
        var digits = 0
        while (idx < n && hex_digit(int(view[idx])) >= 0) {
            v = v * 16 + hex_digit(int(view[idx]))
            idx++
            digits++
        }
        if (digits == 0) {
            return -1
        }
        out |> push(uint8(v & 255))
        return idx
    }
    if (e >= '0' && e <= '7') {
        var v = e - '0'
        var digits = 1
        while (idx < n && digits < 3 && int(view[idx]) >= '0' && int(view[idx]) <= '7') {
            v = v * 8 + int(view[idx]) - '0'
            idx++
            digits++
        }
        out |> push(uint8(v & 255))
        return idx
    }
    out |> push(uint8(e))
    return idx
}

// the bytes of a C string literal as clang spells it in the dump: quoted, escapes intact,
// adjacent pieces concatenated; the terminating NUL is appended here
def private literal_bytes(spelled : string; var out : array<uint8>) : bool {
    var ok = true
    peek_data(spelled) $(view) {
        var in_quotes = false
        var idx = 0
        let n = length(view)
        while (idx < n && ok) {
            let b = int(view[idx])
            idx++
            if (!in_quotes) {
                in_quotes = b == '"'
            } elif (b == '"') {
                in_quotes = false
            } elif (b != '\\') {
                out |> push(uint8(b))
            } else {
                idx = decode_escape(view, idx, out)
                ok = idx >= 0
            }
        }
    }
    out |> push(0u8)
    return ok
}

// the C-IR spelling of a floating literal: clang's decimal text through the CRT and back as
// a hex-float, bit-exact and diff-stable
def private hex_float(decimal : string) : string {
    let text = unsafe(reinterpret<uint8?>(decimal))
    return hex_of(unsafe(crt::strtod(text, null)))
}

// `v` in C's hexadecimal floating spelling (`%a`), a NaN as `nan(<payload>)`
def private hex_of(v : double) : string {
    if (is_nan(v)) {
        // strtod reads a quiet NaN's payload back from `nan(0xp)`, its sign from `-`; a signaling
        // one, its quiet bit clear, is `nans(0xp)` (`signaling_nan_bits`)
        let bits = bits_of(v)
        return "{(bits >> 63ul) != 0ul ? "-" : ""}{(bits & 0x8000000000000ul) != 0ul ? "nan" : "nans"}({bits & 0x7fffffffffffful})"
    }
    var buf : uint8[64]
    var out = unsafe(addr(buf[0]))
    let spec = unsafe(reinterpret<uint8?>("%a"))
    let n = unsafe(crt::snprintf_double(out, uint64(typeinfo dim(buf)), spec, v))
    let rendered = unsafe(reinterpret<string>(out))
    return slice(rendered, 0, n)
}

def private linkage_name(d : Dumper; c_name : string) : string => d.linkage_names?[c_name] ?? c_name

// the name a reference binds to: the declaration clang resolved, by its id; a declaration
// outside the program (a libc function, `stderr`) by its file-scope name
def private bound_name(d : Dumper; referenced : JsonValue?) : string {
    let bound = d.decl_names?[referenced?["id"] ?? ""] ?? ""
    return empty(bound) ? linkage_name(d, referenced?["name"] ?? "") : bound
}

def private dump_args(var d : Dumper; kids : JsonValue?; from : int; count : int; var x : CirExpr?) : bool {
    x.args |> reserve(count - from)
    for (idx in range(from, count)) {
        var arg = dump_expr(d, (kids as _array)[idx])
        if (arg == null) {
            return false
        }
        x.args |> push(arg)
    }
    return true
}

def private child_expr(var d : Dumper; kids : JsonValue?; idx : int) : CirExpr? =>
    dump_expr(d, (kids as _array)[idx])

def private dump_cast(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    // a `__builtin_*` reference decays by clang's own kind, which the pinned list spells as the
    // plain decay (docs/probe-findings.md F23)
    let raw = js?["castKind"] ?? ""
    let ck = raw == "BuiltinFnToFnPtr" ? "FunctionToPointerDecay" : raw
    let indexed = d.index_base
    d.index_base = false
    if (!key_exists(CAST_KINDS, ck)) {
        fail(d, "unknown castKind `{ck}`", at)
        return null
    }
    if (child_count(js) == 0) {
        fail(d, "cast without operand", at)
        return null
    }
    var inner = child_expr(d, js?["inner"], 0)
    if (inner == null) {
        return null
    } elif (ck == "ArrayToPointerDecay" && !indexed && !literal_kept(d, inner)) {
        delete_expr(inner)
        return null
    }
    return new CirExpr(e = "cast", t = t, cast_kind = ck, explicit_cast = node_kind(js) == "CStyleCastExpr", a = inner)
}

def private dump_unary(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    let opcode = js?["opcode"] ?? ""
    if (opcode == "__extension__" && child_count(js) == 1) {
        // GNU `__extension__` only silences pedantic warnings: the operand is the value
        return child_expr(d, js?["inner"], 0)
    }
    var op = ""
    if (opcode == "++" || opcode == "--") {
        let post = js?["isPostfix"] ?? false
        op = opcode == "++" ? (post ? "postinc" : "preinc") : (post ? "postdec" : "predec")
    } else {
        op = UNARY_OPS?[opcode] ?? ""
    }
    if (empty(op) || child_count(js) == 0) {
        fail(d, "unsupported unary operator `{opcode}`", at)
        return null
    }
    var a = child_expr(d, js?["inner"], 0)
    if (a == null) {
        return null
    } elif (op == "addr" && !literal_kept(d, a)) {
        delete_expr(a)
        return null
    }
    return new CirExpr(e = "un", t = t, op = op, a = a)
}

def private dump_binary(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    let opcode = js?["opcode"] ?? ""
    if (child_count(js) < 2) {
        fail(d, "binary operator without two operands", at)
        return null
    }
    let kids = js?["inner"]
    var a = child_expr(d, kids, 0)
    if (a == null) {
        return null
    }
    var b = child_expr(d, kids, 1)
    if (b == null) {
        delete_expr(a)
        return null
    }
    if (opcode == "=") {
        return new CirExpr(e = "assign", t = t, op = "", a = a, b = b)
    }
    if (opcode == ",") {
        return new CirExpr(e = "comma", t = t, a = a, b = b)
    }
    let compound = COMPOUND_OPS?[opcode] ?? ""
    if (!empty(compound)) {
        return new CirExpr(e = "assign", t = t, op = compound, a = a, b = b)
    }
    let op = BINARY_OPS?[opcode] ?? ""
    if (empty(op)) {
        fail(d, "unsupported binary operator `{opcode}`", at)
        delete_expr(a)
        delete_expr(b)
        return null
    }
    return new CirExpr(e = "bin", t = t, op = op, a = a, b = b)
}

def private dump_conditional(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    if (child_count(js) < 3) {
        fail(d, "conditional without three operands", at)
        return null
    }
    let kids = js?["inner"]
    var x = new CirExpr(e = "cond", t = t)
    x.c = child_expr(d, kids, 0)
    if (x.c != null) {
        x.a = child_expr(d, kids, 1)
    }
    if (x.a != null) {
        x.b = child_expr(d, kids, 2)
    }
    if (x.b == null) {
        delete_expr(x)
        return null
    }
    return x
}

def private dump_call(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    let nkids = child_count(js)
    if (nkids == 0) {
        fail(d, "call without a callee", at)
        return null
    }
    let kids = js?["inner"]
    if (callee_is_builtin((kids as _array)[0], CONSTANT_P)) {
        return dump_constant_p(d, js, t, at)
    }
    if (callee_is_builtin((kids as _array)[0], CLASSIFY_TYPE)) {
        // clang classifies a `_Bool` as 4 where GCC, the suites' reference, gives 1
        let operand = nkids > 1 ? (kids as _array)[1]?["type"] : null
        let spelled = operand?["desugaredQualType"] ?? (operand?["qualType"] ?? "")
        if (spelled == "_Bool" || spelled |> ends_with(" _Bool")) {
            fail(d, "`{CLASSIFY_TYPE}` of a `_Bool` is not lowered (clang's value is not GCC's)", at)
            return null
        }
        return dump_folded(d, js, t, at, CLASSIFY_TYPE)
    }
    let library_ret = callee_kind((kids as _array)[0]) == "FunctionDecl" ? d.library_results?[callee_name((kids as _array)[0])] ?? -1 : -1
    var x = new CirExpr(e = "call", t = library_ret >= 0 ? library_ret : t)
    d.dumping_callee = library_ret >= 0
    x.fn = child_expr(d, kids, 0)
    d.dumping_callee = false
    if (x.fn == null || !dump_args(d, kids, 1, nkids, x)) {
        delete_expr(x)
        return null
    }
    let fp_builtin = fp_builtin_callee(js)
    if (!empty(fp_builtin)) {
        return fp_call_fold(d, js, x, fp_builtin, at)
    }
    return library_ret >= 0 ? new CirExpr(e = "cast", t = t, cast_kind = "IntegralCast", a = x) : x
}

// the copysign builtins and the quiet comparisons, whose call of constant operands clang's -O0
// build stores as its evaluator's fold (`register_fp_call_fold`)
let private FOLDED_FP_BUILTINS <- {"__builtin_copysign", "__builtin_copysignf", "__builtin_copysignl", "__builtin_isgreater", "__builtin_isgreaterequal", "__builtin_isless", "__builtin_islessequal", "__builtin_islessgreater", "__builtin_isunordered"}

// a call clang's evaluator folds none of (`register_fp_call_fold`)
let private FP_CALL_NONE = -1

// the builtin of `FOLDED_FP_BUILTINS` call node `js` calls, "" for any other callee
def private fp_builtin_callee(js : JsonValue?) : string {
    if (child_count(js) == 0) {
        return ""
    }
    let callee = (js?["inner"] as _array)[0]
    let name = callee_name(callee)
    return key_exists(FOLDED_FP_BUILTINS, name) && callee_kind(callee) == "FunctionDecl" ? name : ""
}

// clang's fold of call cursor `c` of a builtin of `FOLDED_FP_BUILTINS`, by its key and instance:
// its evaluator's value where it folds one (the NaN sign its `APFloat` gives, the `FENV_ROUND`
// direction, no inexact operation under `FENV_ACCESS ON`; a `long double` operand's the `double`
// one, as the parse lays the type out), else `FP_CALL_NONE`
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#local-folds")]
def private register_fp_call_fold(var d : Dumper; var c : CXCursor) {
    let name = string(clang_getCursorSpelling(c))
    if (!key_exists(FOLDED_FP_BUILTINS, name) || !calls_builtin(c, name) || d.unwritten_exprs > 0) {
        return
    }
    let instance = instance_key(d, d.fp_call_instances, c)
    var v = ContextValue(k = FP_CALL_NONE)
    var res = clang_Cursor_Evaluate(c)
    if (res != null) {
        let kind = clang_EvalResult_getKind(res)
        if (kind == CXEvalResultKind.Int) {
            v = ContextValue(k = CV_INT, i = clang_EvalResult_getAsLongLong(res))
        } elif (kind == CXEvalResultKind.Float) {
            v = ContextValue(k = CV_FLOAT, f = clang_EvalResult_getAsDouble(res))
        }
        clang_EvalResult_dispose(res)
    }
    let key = cursor_key(d, c)
    get(d.fp_call_by_loc, key) $(met) {
        if (met.k != v.k || met.i != v.i || bits_of(met.f) != bits_of(v.f)) {
            d.fp_call_splits |> insert(key)
        }
    }
    d.fp_call_by_loc[key] = v
    d.fp_call_by_instance[instance] = v
}

// call `x` of builtin `name` that node `js` dumps as clang's fold where its evaluator folds one
// (`register_fp_call_fold`): the floating or integer literal; one whose operands are not the
// constants the dump knows is refused; a call clang folds none of stays
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#local-folds")]
def private fp_call_fold(var d : Dumper; js : JsonValue?; var x : CirExpr?; name : string; at : CirLoc) : CirExpr? {
    let key = node_key(d, js)
    var v = d.fp_call_by_loc?[key] ?? ContextValue(k = FP_CALL_NONE)
    if (key_exists(d.fp_call_splits, key)) {
        let instance = node_instance_key(d, d.fp_call_instances, "`{name}` call", js, at)
        v = d.fp_call_by_instance?[instance] ?? ContextValue(k = FP_CALL_NONE)
    }
    if (!empty(d.error)) {
        delete_expr(x)
        return null
    } elif (v.k == FP_CALL_NONE) {
        return x
    }
    var budget = CONSTANT_OPERAND_NODES
    var constant = true
    for (arg in x.args) {
        constant = constant && constant_operand(d, arg, budget)
    }
    if (!constant) {
        fail(d, "a `{name}` call clang folds whose operands the dump does not read as constants is not lowered yet", at)
        delete_expr(x)
        return null
    }
    var lit = v.k == CV_FLOAT ? new CirExpr(e = "float_lit", t = x.t, v = hex_of(v.f)) : new CirExpr(e = "int_lit", t = x.t, v = "{v.i}")
    lit.macro = x.macro
    delete_expr(x)
    return lit
}

// the name a callee references through its decay and parentheses, "" for any other callee
def private callee_name(js : JsonValue?) : string {
    let kind = node_kind(js)
    if (child_count(js) > 0 && (kind == "ImplicitCastExpr" || kind == "ParenExpr")) {
        return callee_name((js?["inner"] as _array)[0])
    }
    return kind == "DeclRefExpr" ? js?["referencedDecl"]?["name"] ?? "" : ""
}

// whether callee `js` is the builtin `name`, not a declaration of the program by that name
def private callee_is_builtin(js : JsonValue?; name : string) : bool =>
    callee_name(js) == name && callee_kind(js) == "FunctionDecl"

// the declaration kind a callee references as `callee_name` reads it, "" for any other callee
def private callee_kind(js : JsonValue?) : string {
    let kind = node_kind(js)
    if (child_count(js) > 0 && (kind == "ImplicitCastExpr" || kind == "ParenExpr")) {
        return callee_kind((js?["inner"] as _array)[0])
    }
    return kind == "DeclRefExpr" ? js?["referencedDecl"]?["kind"] ?? "" : ""
}

// a `__builtin_constant_p` call is the integer literal clang's answer is, so the argument is
// never dumped, let alone evaluated
[arch(at="ARCHITECTURE_DUMPER.md#builtin-constant-p")]
def private dump_constant_p(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    let key = node_key(d, js)
    var v = d.constant_p_by_loc?[key] ?? CONSTANT_P_UNSEEN
    if (v == CONSTANT_P_SPLIT) {
        let instance = node_instance_key(d, d.constant_p_instances, "`{CONSTANT_P}` call", js, at)
        if (!empty(d.error)) {
            return null
        }
        v = d.constant_p_by_instance?[instance] ?? CONSTANT_P_UNSEEN
    }
    if (v >= 0) {
        return new CirExpr(e = "int_lit", t = t, v = "{v}")
    }
    if (v == CONSTANT_P_NESTED) {
        fail(d, "a `__builtin_constant_p` whose argument holds another one clang cannot fold is not lowered (the -O0 answer is the code generator's)", at)
    } elif (v == CONSTANT_P_COMMA) {
        fail(d, "a `__builtin_constant_p` over a comma operator clang cannot fold is not lowered (the -O0 answer is the code generator's, which emits a constant across a comma)", at)
    } else {
        fail(d, "`__builtin_constant_p`: libclang reports no call at this location", at)
    }
    return null
}

// a `__builtin_classify_type` call or a `__builtin_types_compatible_p` trait (`what`) is the
// integer literal of clang's fold of the node (`register_trait_value`): its operands are types,
// or an expression C never evaluates, and are not dumped
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#folded-builtins")]
def private dump_folded(var d : Dumper; js : JsonValue?; t : int; at : CirLoc; what : string) : CirExpr? {
    var v = 0l
    if (!clang_trait_value(d, js, at, what, v)) {
        return null
    }
    return new CirExpr(e = "int_lit", t = t, v = "{v}")
}

// `__builtin_choose_expr(c, a, b)` is the operand clang chose, by the value its dump gives the
// constant `c`; neither `c` nor the other operand is dumped
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#folded-builtins")]
def private dump_choose(var d : Dumper; js : JsonValue?; at : CirLoc) : CirExpr? {
    let kids = js?["inner"]
    let chosen = child_count(js) == 3 ? (kids as _array)[0]?["value"] ?? "" : ""
    if (empty(chosen)) {
        fail(d, "`__builtin_choose_expr`: the dump gives its condition no value", at)
        return null
    }
    return child_expr(d, kids, chosen == "0" ? 2 : 1)
}

// child `idx` of `kids`, a subscript's operand or an arrow's base: an array's decay there is read
// through, which lets no literal's address escape (`index_base`)
def private index_operand(var d : Dumper; kids : JsonValue?; idx : int) : CirExpr? {
    let kid = (kids as _array)[idx]
    d.index_base = node_kind(kid) == "ImplicitCastExpr" && (kid?["castKind"] ?? "") == "ArrayToPointerDecay"
    var x = dump_expr(d, kid)
    d.index_base = false
    return x
}

def private dump_subscript(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    if (child_count(js) < 2) {
        fail(d, "subscript without two operands", at)
        return null
    }
    let kids = js?["inner"]
    var x = new CirExpr(e = "index", t = t)
    x.base = index_operand(d, kids, 0)
    if (x.base != null) {
        x.i = index_operand(d, kids, 1)
    }
    if (x.i == null) {
        delete_expr(x)
        return null
    }
    if (d.tu.types[x.base.t].k != "ptr" && !is_builtin_va_list(d.tu, x.base.t)) {
        // C's `i[p]` is `p[i]`: the pointer operand is the base whichever side spells it (msvc's
        // `va_list`, a `char *`, is the record in the table), and the node says the index was
        // written first, which clang evaluates first
        var index = x.base
        x.base = x.i
        x.i = index
        x.i_first = true
    }
    return x
}

// `sizeof` and `_Alignof` (clang's `alignof`, which C23's `alignof` spells too) of a type or
// an expression's type, with clang's value; GNU `__alignof__` (clang's `__alignof`) likewise
def private dump_sizeof(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    let trait = js?["name"] ?? ""
    if (trait != "sizeof" && trait != "alignof" && trait != GNU_ALIGNOF) {
        fail(d, "`{trait}` is not dumped yet", at)
        return null
    }
    var of_t = -1
    let arg_type = js?["argType"]
    if (is_present(arg_type)) {
        d.type_operand = true
        d.operand_key = empty(d.shared_tags) ? "" : begin_key(d, js)
        d.operand_site = begin_key(d, js)
        if ((d.typeof_operands?[d.operand_site] ?? "") == "?") {
            // the key's instances differ: the node's instance's operands
            d.operand_site = node_instance_key(d, d.trait_instances, "`{trait}`", js, at)
        }
        // an operand whose type holds a `typeof` is read as the source spells it, whose
        // `typeof (e)`s libclang's operands follow: the desugared spelling of `typeof (b)` is
        // `b`'s declared type, `typeof (n)[3]`, and of a typedef name `TB` its declaration's
        let named = arg_type?["qualType"] ?? ""
        let sugared = find(named, TYPEOF) >= 0 || find(arg_type?["desugaredQualType"] ?? "", TYPEOF) >= 0
        // a variable-length operand type is refused at its size expression, the node's first child
        let type_at = child_count(js) > 0 && has_variable_dimension(named) ? loc_of(d, (js?["inner"] as _array)[0]) : at
        of_t = type_from_qual(d, sugared ? named : type_spelling(d, arg_type), type_at)
        d.operand_site = ""
        d.operand_key = ""
        d.type_operand = false
    } elif (child_count(js) > 0) {
        d.unevaluated++
        var operand = child_expr(d, js?["inner"], 0)
        d.unevaluated--
        if (operand == null) {
            return null
        }
        of_t = operand.t
        delete_expr(operand)
    }
    if (of_t < 0) {
        return null
    }
    if (trait == GNU_ALIGNOF) {
        return dump_clang_trait(d, js, t, of_t, at, "alignof_v", "__alignof__")
    }
    let k = d.tu.types[of_t].k
    if (k == "func" || k == "void") {
        // GNU sizes a function type and `void` 1 and aligns them as the target does: clang's values
        return dump_clang_trait(d, js, t, of_t, at, trait == "sizeof" ? "sizeof_v" : "alignof_v", trait == "sizeof" ? "sizeof" : "_Alignof")
    }
    if (trait == "alignof") {
        let aligned = typedef_alignment(d, js, at)
        if (aligned == 0) {
            return null
        }
        let align = aligned > 0 ? aligned : type_align(d.tu, of_t)
        if (align < 0) {
            fail(d, "alignof of a type without an alignment", at)
            return null
        }
        return new CirExpr(e = "alignof_v", t = t, trait_v = uint64(align), of_t = of_t)
    }
    let size = type_size(d.tu, of_t)
    if (size < 0l) {
        fail(d, "sizeof of a type without a size", at)
        return null
    }
    return new CirExpr(e = "sizeof_v", t = t, trait_v = uint64(size), of_t = of_t)
}

let GNU_ALIGNOF = "__alignof"

// the `e` node (`sizeof_v` or `alignof_v`) of trait `what` with clang's value (`register_trait_value`):
// GNU `__alignof__` of a type or an expression, since it is the preferred alignment, and of a
// declaration its own, and GNU's size and alignment of a function type and of `void`, none of which
// the interned type `of_t` tells; the emitter spells das's value of the type where the two agree
def private dump_clang_trait(var d : Dumper; js : JsonValue?; t, of_t : int; at : CirLoc; e, what : string) : CirExpr? {
    var v = 0l
    if (!clang_trait_value(d, js, at, what, v)) {
        return null
    }
    return new CirExpr(e = e, t = t, trait_v = uint64(v), of_t = of_t)
}

// the JSON type of the operand of trait node `js`: its `argType`, else its expression's
def private trait_operand_type(js : JsonValue?) : JsonValue const? {
    let arg_type = js?["argType"]
    if (is_present(arg_type) || child_count(js) == 0) {
        return arg_type
    }
    return (js?["inner"] as _array)[0]?["type"]
}

// clang's alignment of the operand of `_Alignof` node `js` when an `aligned` typedef sets it (the
// interned type has lost the typedef): the attribute's value; -1 when no aligned typedef sets
// the operand's alignment, 0 with the error set when one does where the dumper reads no value
def private typedef_alignment(var d : Dumper; js : JsonValue?; at : CirLoc) : int {
    let spelled = trait_operand_type(js)
    let qual = spelled?["qualType"] ?? ""
    let id = spelled?["typeAliasDeclId"] ?? ""
    var align = key_exists(d.aligned_ids, id) ? d.aligned_ids?[id] ?? 0 : -1
    if (align < 0) {
        for (word in aligning_words(qual)) {
            if (key_exists(d.aligned_names, word)) {
                align = 0
            }
        }
    }
    if (align == 0) {
        fail(d, "`_Alignof({qual})`: an `aligned` typedef whose alignment the dump does not give (an array's element, or one with no value) is not lowered yet; an aligned type is marshal-only", at)
    }
    return align
}

def private dump_member(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    var base = (js?["isArrow"] ?? false) ? index_operand(d, js?["inner"], 0) : child_expr(d, js?["inner"], 0)
    if (base == null) {
        return null
    }
    let arrow = js?["isArrow"] ?? false
    let rec = arrow ? (d.tu.types[base.t].k == "ptr" ? d.tu.types[base.t].to : -1) : base.t
    let name = js?["name"] ?? ""
    // an anonymous member is the unnamed field of the member's own record type
    let field = member_index(d, rec, name, t)
    if (field < 0 && rec >= 0 && d.tu.types[rec].size < 0) {
        // a record of an external file (a system header's `struct lconv`, `struct tm`) has no
        // layout here
        fail(d, "member `{name}` of `{d.tu.types[rec].spell}`, a record no file of the program defines, is not lowered yet", at)
        delete_expr(base)
        return null
    }
    if (field < 0) {
        fail(d, "member `{name}` is not a direct field of the base's type", at)
        delete_expr(base)
        return null
    }
    return new CirExpr(e = "member", t = t, base = base, field = field, arrow = arrow)
}

// clang's semantic form: one child per field (an unnamed bitfield has none) or element in
// order, `ImplicitValueInitExpr` for a slot the source left out, which the positional form
// leaves to its zero; an array with a trailing run of zeros lists the filler first under
// `array_filler`, then the elements up to the last one written
def private dump_init_list(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    let k = d.tu.types[t].k
    if (k == "union") {
        return dump_union_init(d, js, t, at)
    }
    if (k != "struct" && k != "array" && child_count(js) == 1) {
        // `T *p = { NULL }`, `int n = { 3 }`: a scalar's braced value is the unbraced one, which
        // clang already converted to the scalar's type
        return dump_expr(d, (js?["inner"] as _array)[0])
    }
    if (k != "struct" && k != "array") {
        fail(d, "`{k}` initializer lists are not dumped yet", at)
        return null
    }
    let filled = is_present(js?["array_filler"])
    let entries = filled ? js?["array_filler"] : js?["inner"]
    let count = entries != null && entries is _array ? length(entries as _array) : 0
    let first = filled ? 1 : 0
    if (k == "array" && !filled && count == 1 && node_kind((entries as _array)[0]) == "StringLiteral" && node_type(d, (entries as _array)[0], at) == t) {
        // `char s[] = { "ab" }`: clang types the literal as the whole array, which is the
        // unbraced `char s[] = "ab"`
        return dump_expr(d, (entries as _array)[0])
    }
    var x = new CirExpr(e = "init_list", t = t)
    x.init_items |> reserve(count)
    for (idx in range(first, count)) {
        let kid = (entries as _array)[idx]
        // a file-scope compound literal wraps each left-out slot in a `ConstantExpr`
        let wrapped = node_kind(kid) == "ConstantExpr" && child_count(kid) == 1 && node_kind((kid?["inner"] as _array)[0]) == "ImplicitValueInitExpr"
        continue if (node_kind(kid) == "ImplicitValueInitExpr" || wrapped)
        let pos = k == "struct" ? initialized_field(d.tu.types[t], idx - first) : idx - first
        let slot_t = k != "struct" ? d.tu.types[t].elem : (pos >= 0 && pos < length(d.tu.types[t].fields) ? d.tu.types[t].fields[pos].t : -1)
        var v = dump_initializer(d, kid, slot_t)
        if (v == null) {
            delete_expr(x)
            return null
        }
        x.init_items |> push(CirInitItem(pos = pos, v = v))
    }
    return x
}

// initializer `js` of an object of type `object_t`: a braced list is that type
def private dump_initializer(var d : Dumper; js : JsonValue?; object_t : int) : CirExpr? {
    d.list_type = node_kind(js) == "InitListExpr" ? object_t : -1
    var x = dump_expr(d, js)
    d.list_type = -1
    return x
}

// the initializer of static-storage variable `decl`, its floating arithmetic clang's folds
// (`static_fold`): the variable's instance counts the declarations at its key as the libclang
// walk does, in the unit's order, so a file included twice gives each inclusion its own
def private dump_static_initializer(var d : Dumper; decl : JsonValue?; init : int; object_t : int) : CirExpr? {
    let var_key = node_key(d, decl)
    let instance = "{var_key}#{d.static_vars_dumped?[var_key] ?? 0}"
    d.static_vars_dumped[var_key] = (d.static_vars_dumped?[var_key] ?? 0) + 1
    return dump_folded_initializer(d, decl, init, object_t, instance)
}

// the initializer of automatic variable `decl`: clang's folds where its -O0 build emits the
// initializer as its fold (`register_local_folds`), else as spelled; the instance counts every
// automatic variable with an initializer at its key, as the libclang walk does
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#local-folds")]
def private dump_local_initializer(var d : Dumper; decl : JsonValue?; init : int; object_t : int) : CirExpr? {
    let var_key = node_key(d, decl)
    let instance = "{var_key}#L{d.local_vars_dumped?[var_key] ?? 0}"
    d.local_vars_dumped[var_key] = (d.local_vars_dumped?[var_key] ?? 0) + 1
    let root = (decl?["inner"] as _array)[init]
    if (!key_exists(d.local_constants, instance)) {
        return dump_initializer(d, root, object_t)
    }
    let k = d.tu.types[object_t].k
    if (k != "array" && k != "struct" && k != "union") {
        // a scalar holds its initializer's run-time value: its direct reads are the fold
        var x = dump_initializer(d, root, object_t)
        if (x != null) {
            note_read_fold(d, decl, x, instance)
        }
        return x
    }
    var x = dump_folded_initializer(d, decl, init, object_t, instance, true)
    if (x == null && empty(d.error)) {
        // a node needing a fold that has none: the aggregate computes as spelled
        x = dump_initializer(d, root, object_t)
    }
    return x
}

// the fold of direct reads of `const` scalar `decl` (`local_read_folds`), whose initializer the
// dump gave as `x`, where clang's fold of it is not the value das computes: das computes another,
// or reads no value of an integer initializer of constants (`1 << 40`, `(long long)1e30`), or, in
// a unit spelling `FENV_ROUND`, of a floating one
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#local-folds")]
def private note_read_fold(var d : Dumper; decl : JsonValue?; x : CirExpr?; instance : string) {
    let ty & = unsafe(d.tu.types[x.t])
    if (ty.k != "float" && ty.k != "int" && ty.k != "enum") {
        return
    }
    var folded : ContextValue
    var tagged = false
    get(d.fold_trees, instance) $(nodes) {
        tagged = nodes[0].folded && !empty(nodes[0].tag)
        folded = nodes[0].value
    }
    var own : ContextValue
    let computed = default_value(d, x, own)
    var budget = CONSTANT_OPERAND_NODES
    let differs = computed ? own.k != folded.k || (own.k == CV_INT ? own.i != folded.i : bits_of(own.f) != bits_of(folded.f)) : d.fenv_round || (ty.k != "float" && constant_operand(d, x, budget))
    if (!tagged || (ty.k == "float") != (folded.k == CV_FLOAT)) {
        return
    }
    d.local_const_values[decl?["id"] ?? ""] = folded
    if (differs) {
        d.local_read_folds[decl?["id"] ?? ""] = folded
    }
}

// node `x` the dump gives for `js`, or the fold of a direct read of a `const` scalar local where
// its reads are clang's fold (`note_read_fold`): an lvalue-to-rvalue conversion of a reference
// to it, through parentheses; an address or a read through a pointer reads its storage. A direct
// read das computes alike keeps its spelling and holds the fold, a constant operand of the
// operations enclosing it (`invalid_operation_fold`)
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#local-folds")]
def private read_fold(var d : Dumper; js : JsonValue?; var x : CirExpr?) : CirExpr? {
    if (empty(d.local_const_values) || node_kind(js) != "ImplicitCastExpr" || (js?["castKind"] ?? "") != "LValueToRValue" || child_count(js) != 1) {
        return x
    }
    let id = referenced_id((js?["inner"] as _array)[0])
    if (!key_exists(d.local_read_folds, id)) {
        return key_exists(d.local_const_values, id) ? held_value(d, x, d.local_const_values?[id] ?? ContextValue()) : x
    }
    var lit = fold_literal(d, x.t, d.local_read_folds?[id] ?? ContextValue())
    lit.macro = x.macro
    return lit
}

// the declaration id a reference `js` names below its parentheses, "" for any other node
// (`read_fold`)
def private referenced_id(js : JsonValue?) : string {
    let kind = node_kind(js)
    if (kind == "ParenExpr" && child_count(js) == 1) {
        return referenced_id((js?["inner"] as _array)[0])
    }
    return kind == "DeclRefExpr" ? js?["referencedDecl"]?["id"] ?? "" : ""
}

// whether function `js` computes in constrained floating point, as clang's -O0 build decides for
// the whole function: a block of it (its body, under a file-scope pragma) holds `FENV_ACCESS ON`,
// rounding math, a `FENV_ROUND` other than to nearest, or an exception mode other than `ignore`
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#local-folds")]
def private fn_constrained(js : JsonValue?) : bool {
    let fp = js?["fpoptions"]
    if (fp != null && ((fp?["AllowFEnvAccess"] ?? 0l) != 0l || (fp?["RoundingMath"] ?? 0l) != 0l || (fp?["ConstRoundingMode"] ?? ROUND_TO_NEAREST) != ROUND_TO_NEAREST || (fp?["SpecifiedExceptionMode"] ?? EXCEPTIONS_IGNORED) != EXCEPTIONS_IGNORED)) {
        return true
    }
    for (i in range(child_count(js))) {
        if (fn_constrained((js?["inner"] as _array)[i])) {
            return true
        }
    }
    return false
}

// clang's `SpecifiedExceptionMode` of `ignore` (`fn_constrained`)
let private EXCEPTIONS_IGNORED = 0l

// the condition folds of function `fn` (`register_condition_folds`) joined to the nodes of its
// body `js` (`condition_fold`): each full expression, met in the order and at the site the
// libclang pass meets it, takes its tree's values where its block rounds in a directed mode
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#condition-folds")]
def private join_condition_folds(var d : Dumper; js : JsonValue?; fn : string; used : bool) : bool {
    d.condition_used = used
    d.condition_folds |> clear()
    d.condition_dump_counts |> clear()
    if (!key_exists(d.condition_sites, fn)) {
        return true
    }
    join_full_expressions(d, js, fn, ROUND_TO_NEAREST, false)
    return empty(d.error)
}

// the full expressions under dump node `js` of function `fn`, as `walk_full_expressions` meets
// them, each joined to its tree (`join_full_expression`); `round` and `access` are the block's
// `ConstRoundingMode` and `FENV_ACCESS`
def private join_full_expressions(var d : Dumper; js : JsonValue?; fn : string; round : int64; access : bool) {
    let kind = node_kind(js)
    var mode = round
    var fenv_access = access
    let fp = kind == "CompoundStmt" ? js?["fpoptions"] : null
    if (fp != null) {
        mode = fp?["ConstRoundingMode"] ?? mode
        fenv_access = is_present(fp?["AllowFEnvAccess"]) ? (fp?["AllowFEnvAccess"] ?? 0l) != 0l : fenv_access
    }
    let directed = !fenv_access && DIRECTED_ROUNDINGS |> has_value(mode)
    let statement = ends_with(kind, "Stmt") && kind != "GCCAsmStmt" && kind != "MSAsmStmt"
    let n = child_count(js)
    for (i in range(n)) {
        let kid = (js?["inner"] as _array)[i]
        let k = node_kind(kid)
        if (is_dump_expression(k)) {
            if (statement && (kind != "CaseStmt" || i == n - 1)) {
                join_full_expression(d, kid, fn, directed)
            }
            join_full_expressions(d, kid, fn, mode, fenv_access)
        } elif (k == "VarDecl" && is_present(kid?["init"]) && (kid?["storageClass"] ?? "") != "static" && (kid?["storageClass"] ?? "") != "extern") {
            var at = -1
            for (j in range(child_count(kid))) {
                at = is_dump_expression(node_kind((kid?["inner"] as _array)[j])) ? j : at
            }
            if (at >= 0) {
                let init = (kid?["inner"] as _array)[at]
                join_full_expression(d, init, fn, directed)
                join_full_expressions(d, init, fn, mode, fenv_access)
            }
        } elif (ends_with(k, "Stmt")) {
            join_full_expressions(d, kid, fn, mode, fenv_access)
        }
    }
}

// clang's `ConstRoundingMode`s of a directed rounding: toward zero, upward, downward, to nearest
// with ties away from zero
let private DIRECTED_ROUNDINGS <- [0l, 2l, 3l, 4l]

// whether dump kind `kind` is an expression's
def private is_dump_expression(kind : string) : bool => ends_with(kind, "Expr") || ends_with(kind, "Operator") || ends_with(kind, "Literal")

// full expression `js` of function `fn` joined to the tree the libclang pass recorded at its site
// and index, its values taken where its block rounds in a directed mode (`directed`)
def private join_full_expression(var d : Dumper; js : JsonValue?; fn : string; directed : bool) {
    let site = "{fn}#{begin_key(d, js)}"
    let ordinal = d.condition_dump_counts?[site] ?? 0
    d.condition_dump_counts[site] = ordinal + 1
    let key = "{site}#{ordinal}"
    if (d.condition_used && key_exists(d.condition_used_trees, key)) {
        d.condition_trees[key] <- d.condition_used_trees[key]
    }
    if (directed) {
        get(d.condition_trees, key) $(nodes) {
            join_condition_node(d, js, nodes, 0, js, false, 0l)
        }
    }
    d.condition_trees |> erase(key)
    d.condition_used_trees |> erase(key)
}

// the values of condition node `n` of `nodes` and the nodes under it given to dump node `js` and
// the nodes under it by tree position, as `pair_folds` pairs them: a value goes to the outermost
// dump node at its place (`top`; `held` and `value` carry it past the implicit conversions one tree
// holds alone); a value where the trees part fails closed
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#condition-folds")]
def private join_condition_node(var d : Dumper; js : JsonValue?; nodes : array<CondNode>; n : int; top : JsonValue?; held : bool; value : int64) {
    let holds = held || nodes[n].folds
    let v = held ? value : nodes[n].value
    let dump_wrapper = is_dump_wrapper(js)
    let cursor_wrapper = is_condition_wrapper(nodes[n])
    if (dump_wrapper && cursor_wrapper && node_kind(js) == "ImplicitCastExpr") {
        join_condition_node(d, (js?["inner"] as _array)[0], nodes, nodes[n].kids[0], top, holds, v)
        return
    } elif (dump_wrapper) {
        join_condition_node(d, (js?["inner"] as _array)[0], nodes, n, top, holds, v)
        return
    } elif (cursor_wrapper) {
        join_condition_node(d, js, nodes, nodes[n].kids[0], top, holds, v)
        return
    }
    let kind = node_kind(js)
    if (kind == "InitListExpr" && nodes[n].kind == "InitListExpr") {
        var designated = false
        for (k in nodes[n].kids) {
            designated = designated || list_item_value(nodes, k) != k
        }
        var seen : table<string; int>
        for (k in nodes[n].kids) {
            let at = list_item_value(nodes, k)
            let ordinal = seen?[nodes[at].at] ?? 0
            seen[nodes[at].at] = ordinal + 1
            var found : array<JsonValue?>
            dump_list_items(d, js, nodes[at].at, nodes[at].kind == "InitListExpr", found)
            if (ordinal < length(found) && (!designated || length(found) == 1)) {
                join_condition_node(d, found[ordinal], nodes, at, found[ordinal], false, 0l)
            }
        }
        return
    }
    let op = kind == "BinaryOperator" || kind == "CompoundAssignOperator" ? js?["opcode"] ?? "" : ""
    let parts = nodes[n].kind != cursor_kind_of(kind) || nodes[n].op != op
    if ((parts && (holds || holds_folds(nodes, n))) || (!parts && length(nodes[n].kids) != child_count(js) && holds_folds(nodes, n) && !nodes[n].folds)) {
        fail(d, "a condition clang folds under `#pragma STDC FENV_ROUND` at a node the dump's tree parts from libclang's at", loc_of(d, js))
        return
    } elif (parts) {
        return
    }
    if (holds) {
        d.condition_folds[unsafe(reinterpret<uint64>(top))] = v
    }
    if (length(nodes[n].kids) == child_count(js)) {
        for (i in range(child_count(js))) {
            let kid = (js?["inner"] as _array)[i]
            join_condition_node(d, kid, nodes, nodes[n].kids[i], kid, false, 0l)
        }
    }
}

// node `x` the dump gives for `js`, or the literal of the value clang's -O0 build folds it to in a
// directed rounding (`join_condition_folds`), the macro arguments it stands for kept
[arch(at="ARCHITECTURE_DUMPER_FOLDS.md#condition-folds")]
def private condition_fold(var d : Dumper; js : JsonValue?; var x : CirExpr?) : CirExpr? {
    let key = unsafe(reinterpret<uint64>(js))
    if (!key_exists(d.condition_folds, key)) {
        return x
    }
    var lit = fold_literal(d, x.t, ContextValue(k = CV_INT, i = d.condition_folds?[key] ?? 0l))
    lit.macro_args <- x.macro_args
    return lit
}

// initializer `init` of variable `decl`, its nodes joined to the fold tree of `instance`
// (`static_fold`)
def private dump_folded_initializer(var d : Dumper; decl : JsonValue?; init : int; object_t : int; instance : string; local : bool = false) : CirExpr? {
    d.static_var = instance
    let root = (decl?["inner"] as _array)[init]
    get(d.fold_trees, d.static_var) $(nodes) {
        pair_folds(d, root, nodes, 0)
    }
    d.fold_pending = 0
    var x = dump_initializer(d, root, object_t)
    if (d.fold_pending > 0 && local) {
        // an automatic aggregate is dumped again as spelled (`dump_local_initializer`)
        delete_expr(x)
        x = null
    } elif (d.fold_pending > 0) {
        fail(d, "a static initializer node clang folds where das computes another value, joined to no fold of clang's", loc_of(d, decl))
    }
    d.static_var = ""
    d.static_values |> clear()
    d.node_folds |> clear()
    return x
}

// `(T){...}`: the `compound_lit` node over its initializer list; a scalar's list (`(int){5}`)
// holds its one value at position 0, none for `(int){}`; null with the error set where das places
// the literal short of its `aligned` typedef's alignment (`object_aligned`)
[arch(at="ARCHITECTURE_OBJECT_ALIGNMENT.md#object-alignment")]
def private dump_compound_literal(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    if (child_count(js) != 1 || node_kind((js?["inner"] as _array)[0]) != "InitListExpr") {
        fail(d, "a compound literal without an initializer list", at)
        return null
    }
    // an object outside every function is of static storage, any other one automatic; refused where
    // its address escapes (`literal_kept`)
    let error = object_alignment_error(d, "", js?["type"], 0, t, !empty(d.current_fn))
    let list = (js?["inner"] as _array)[0]
    var init : CirExpr?
    let k = d.tu.types[t].k
    if (k == "struct" || k == "union" || k == "array") {
        init = dump_init_list(d, list, t, at)
    } else {
        init = new CirExpr(e = "init_list", t = t)
        if (child_count(list) == 1) {
            var v = child_expr(d, list?["inner"], 0)
            if (v == null) {
                delete_expr(init)
                return null
            }
            init.init_items |> push(CirInitItem(pos = 0, v = v))
        } elif (child_count(list) > 1) {
            fail(d, "a scalar compound literal of {child_count(list)} values", at)
            delete_expr(init)
            return null
        }
    }
    if (init == null) {
        return null
    }
    var x = new CirExpr(e = "compound_lit", t = t, init = init)
    d.literal_refusals |> erase(intptr(x))
    if (!empty(error)) {
        d.literal_refusals[intptr(x)] = (what = error, at = at)
    }
    return x
}

// false with the error set where the compound literal lvalue `x` names (`compound_literal_root`)
// lets its address escape - under `&` or an array's decay - and das places it short of its alignment
[arch(at="ARCHITECTURE_OBJECT_ALIGNMENT.md#object-alignment")]
def private literal_kept(var d : Dumper; x : CirExpr?) : bool {
    let root = d.unevaluated > 0 ? 0ul : compound_literal_root(x)
    var kept = true
    if (root != 0ul) {
        get(d.literal_refusals, root) $(held) {
            fail(d, held.what, held.at)
            kept = false
        }
    }
    return kept
}

// a union's initializer: clang names the member it initializes under `field` and gives at
// most one child, none for `{}`, which leaves the union zero; a `field` named `""` is an
// anonymous member (C11 6.7.2.1p13), the one of the child's record type
def private dump_union_init(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    var x = new CirExpr(e = "init_list", t = t)
    if (child_count(js) == 0) {
        return x
    }
    let name = js?["field"]?["name"] ?? ""
    if (child_count(js) != 1) {
        fail(d, "a union initializer of {child_count(js)} values for member `{name}` is not dumped yet", at)
        delete_expr(x)
        return null
    }
    var v = child_expr(d, js?["inner"], 0)
    if (v == null) {
        delete_expr(x)
        return null
    }
    let pos = member_index(d, t, name, v.t)
    if (pos < 0) {
        fail(d, "a union initializer for member `{name}`, which the union does not hold, is not dumped yet", at)
        delete_expr(v)
        delete_expr(x)
        return null
    }
    x.init_items |> push(CirInitItem(pos = pos, v = v))
    return x
}

// the field index of a record initializer's `slot`-th child: clang initializes every field but
// an unnamed bitfield, which is padding
def private initialized_field(rec : CirType; slot : int) : int {
    var seen = 0
    for (idx, f in range(length(rec.fields)), rec.fields) {
        if (!is_unnamed_bitfield(f)) {
            if (seen == slot) {
                return idx
            }
            seen++
        }
    }
    return slot
}

// whether the `offsetof`s of one key spell one type and member alike, so that any pairing of
// them with the dump's nodes gives each node its value
def private offsetofs_alike(offs : array<ClangOffsetof>) : bool {
    for (off in offs) {
        if (off.type_text != offs[0].type_text || off.member != offs[0].member || off.path != offs[0].path || off.value != offs[0].value) {
            return false
        }
    }
    return true
}

// clang's JSON carries neither the components nor the value of `offsetof(T, f)`
// (docs/probe-findings.md F20): libclang's cursor of the expression gives `T` as the source
// spells it and `f`, a direct field of a record only. Every `offsetof` of one macro expansion
// shares a key (the expansion site, and stddef.h's `__builtin_offsetof` as the spelling), and the
// dump has no location of its member: where the key's `offsetof`s differ, a node takes the cursor
// of its instance (`node_instance_key`, the n-th node in tree order the n-th cursor in object
// order)
[arch(at="ARCHITECTURE_DUMPER.md#file-policy")]
def private dump_offsetof(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    let key = node_key(d, js)
    var off : ClangOffsetof
    var found = false
    var alike = true
    get(d.offsetofs_by_loc, key) $(offs) {
        alike = offsetofs_alike(offs)
        if (alike && !empty(offs)) {
            off = offs[0]
            found = true
        }
    }
    if (!alike) {
        let instance = node_instance_key(d, d.offsetof_instances, "`offsetof`", js, at)
        if (!empty(d.error)) {
            return null
        }
        found = key_exists(d.offsetof_by_instance, instance)
        off = d.offsetof_by_instance?[instance] ?? off
    }
    if (!found) {
        fail(d, "offsetof: libclang reports no `offsetof` at this location", at)
        return null
    }
    // a member path (`a.b`, `a[i]`) is clang's offset (queue row 105)
    if (off.valued) {
        return new CirExpr(e = "int_lit", t = t, v = int_lit_text(off.value, bits_of_value(d, t), false))
    }
    if (off.path) {
        fail(d, "offsetof({off.type_text}, ...): a member path whose index clang's evaluator does not fold is not lowered", at)
        return null
    }
    let of_t = type_from_qual(d, off.type_text, at)
    if (of_t < 0) {
        return null
    }
    let field = member_index(d, of_t, off.member, -1)
    if (field < 0) {
        fail(d, "offsetof: `{off.member}` is not a direct field of `{off.type_text}`", at)
        return null
    }
    return new CirExpr(e = "offsetof", t = t, of_t = of_t, field = field)
}

// a literal node; a character literal's value is clang's unsigned `value` held in the node's type,
// as clang's evaluator reads it (`L'\x80000000'` is -2147483648)
def private dump_literal(var d : Dumper; js : JsonValue?; kind : string; t : int; at : CirLoc) : CirExpr? {
    if (kind == "IntegerLiteral") {
        return new CirExpr(e = "int_lit", t = t, v = js?["value"] ?? "0")
    }
    if (kind == "CharacterLiteral") {
        return new CirExpr(e = "int_lit", t = t, v = "{held_in(d.tu.types[t], js?["value"] ?? 0l)}", is_char = true)
    }
    if (kind == "FloatingLiteral") {
        return new CirExpr(e = "float_lit", t = t, v = hex_float(js?["value"] ?? "0"))
    }
    var x = new CirExpr(e = "str_lit", t = t)
    if (!literal_bytes(js?["value"] ?? "", x.bytes)) {
        fail(d, "unreadable string literal", at)
        delete_expr(x)
        return null
    }
    return x
}

// the name of the object-like macro whose expansion is exactly node `js` (both ends of its range
// expand from one identifier no `(` follows, other than the expansion enclosing the node), and the
// expansion's offset; "" for any other node
[arch(at="ARCHITECTURE_DUMPER.md#macro-names")]
def private macro_expansion(var d : Dumper; js : JsonValue?; var offset : int64&) : string {
    let a = js?["range"]?["begin"]?["expansionLoc"]
    let b = js?["range"]?["end"]?["expansionLoc"]
    if (a == null || b == null || (a?["isMacroArgExpansion"] ?? false)) {
        return ""
    }
    offset = a?["offset"] ?? -1l
    let file = a?["file"] ?? ""
    let len = int(a?["tokLen"] ?? 0l)
    if (offset < 0l || offset + 1l == d.macro_in || (b?["offset"] ?? -1l) != offset || empty(file) || len <= 0) {
        return ""
    }
    // a system header's macro may share its name with a das builtin (`INT_MAX`)
    let defined_in = js?["range"]?["begin"]?["spellingLoc"]?["file"] ?? ""
    if (empty(defined_in) || !in_program(d, defined_in)) {
        return ""
    }
    if (!key_exists(d.macro_texts, file)) {
        d.macro_texts[file] = stat(file).is_reg ? fread(file) : ""
    }
    var name = ""
    peek_data(d.macro_texts[file]) $(t) {
        let at = int(offset)
        if (at + len > length(t) || !(is_alpha(int(t[at])) || int(t[at]) == '_')) {
            return
        }
        var after = at + len
        while (after < length(t) && (int(t[after]) == ' ' || int(t[after]) == '\t')) {
            after++
        }
        if (after >= length(t) || int(t[after]) != '(') {
            name = slice(t, at, at + len)
        }
    }
    return name
}

// whether the `#define` of `name` (in the file the node's first token is spelled in, else the
// main file) has a body that is one operand: a token, a parenthesized group, or a call
def private atomic_body(var d : Dumper; js : JsonValue?; name : string) : bool {
    for (file in [js?["range"]?["begin"]?["spellingLoc"]?["file"] ?? "", d.c_path]) {
        if (empty(file)) {
            continue
        }
        if (!key_exists(d.macro_texts, file)) {
            d.macro_texts[file] = stat(file).is_reg ? fread(file) : ""
        }
        let body = define_body(d.macro_texts?[file] ?? "", name)
        if (!empty(body)) {
            return is_one_operand(body)
        }
    }
    return false
}

// the body of `#define name` in `text`, one line, a trailing comment dropped; "" when absent
def private define_body(text : string; name : string) : string {
    for (raw in split(text, "\n")) {
        let line = strip(raw)
        if (!(line |> starts_with("#"))) {
            continue
        }
        let rest = strip(slice(line, 1))
        if (!(rest |> starts_with("define "))) {
            continue
        }
        let decl = strip(slice(rest, 7))
        if (decl |> starts_with("{name} ") || decl |> starts_with("{name}\t")) {
            let body = strip(slice(decl, length(name)))
            let block_at = find(body, "/*")
            let line_comment = find(body, "//")
            let cut = block_at >= 0 && (line_comment < 0 || block_at < line_comment) ? block_at : line_comment
            return cut >= 0 ? strip(slice(body, 0, cut)) : body
        }
    }
    return ""
}

// whether macro body `body` is one operand: a single token, a parenthesized group, or a name
// followed by one parenthesized group
def private is_one_operand(body : string) : bool {
    var depth = 0
    var first_open = -1
    var closes_at = -1
    var spaced = false
    peek_data(body) $(b) {
        for (i in range(length(b))) {
            let c = int(b[i])
            if (c == '(') {
                if (depth == 0 && first_open < 0) {
                    first_open = i
                }
                depth++
            } elif (c == ')') {
                depth--
                if (depth == 0 && closes_at < 0) {
                    closes_at = i
                }
            } elif (depth == 0 && (c == ' ' || c == '\t' || !(is_alnum(c) || c == '_' || c == '.' || c == '\''))) {
                spaced = true
            }
        }
    }
    if (first_open < 0) {
        return !spaced
    }
    return !spaced && closes_at == length(body) - 1
}

// the name of the object-like macro whose body node `js` spells whole, for a node a macro
// expansion made inside another (`POS_A` in `#define POS_B (POS_A + SIZE_A)`, or in a
// function-like macro's body): both ends spelled in one program file, the first at the body's
// first token and the last ending its last; "" for any other node, and for a node one of whose
// operands spells the same range (`A + A` spelled from two expansions of `#define A 1`)
[arch(at="ARCHITECTURE_DUMPER.md#macro-names")]
def private nested_macro(var d : Dumper; js : JsonValue?) : string {
    let b = js?["range"]?["begin"]
    let e = js?["range"]?["end"]
    if (b?["expansionLoc"] == null || e?["expansionLoc"] == null || (b?["expansionLoc"]?["offset"] ?? -1l) != (e?["expansionLoc"]?["offset"] ?? -2l)) {
        return ""
    }
    let file = b?["spellingLoc"]?["file"] ?? ""
    let first = b?["spellingLoc"]?["offset"] ?? -1l
    let last = e?["spellingLoc"]?["offset"] ?? -1l
    let last_len = e?["spellingLoc"]?["tokLen"] ?? 0l
    if (empty(file) || file != (e?["spellingLoc"]?["file"] ?? "") || first < 0l || last < first || last_len <= 0l || !in_program(d, file)) {
        return ""
    }
    for (idx in range(child_count(js))) {
        if (spells_from_to(below_wrappers((js?["inner"] as _array)[idx]), first, last)) {
            return ""
        }
    }
    if (!key_exists(d.macro_texts, file)) {
        d.macro_texts[file] = stat(file).is_reg ? fread(file) : ""
    }
    var name = ""
    peek_data(d.macro_texts[file]) $(t) {
        name = define_spelling(t, int(first), int(last + last_len))
    }
    return name
}

// node `js` below the wrappers clang adds over an operand with its range
def private below_wrappers(js : JsonValue?) : JsonValue const? {
    let kind = node_kind(js)
    if ((kind == "ImplicitCastExpr" || kind == "ConstantExpr") && child_count(js) > 0) {
        return below_wrappers((js?["inner"] as _array)[0])
    }
    return js
}

// whether node `js`'s range is spelled from offset `first` to `last`
def private spells_from_to(js : JsonValue const?; first, last : int64) : bool =>
    (js?["range"]?["begin"]?["spellingLoc"]?["offset"] ?? -1l) == first && (js?["range"]?["end"]?["spellingLoc"]?["offset"] ?? -1l) == last

// the name of the object-like `#define` of text `t` whose body is bytes `first` to `stop`
// (comments, blanks and line continuations aside); "" when they are no such body
def private define_spelling(t : array<uint8>#; first, stop : int) : string {
    if (stop > length(t)) {
        return ""
    }
    var at = first
    while (at > 0 && int(t[at - 1]) != '\n') {
        at--
    }
    while (continues_line(t, at)) {
        at--
        while (at > 0 && int(t[at - 1]) != '\n') {
            at--
        }
    }
    at = skip_blanks(t, at, first)
    if (at >= first || int(t[at]) != '#') {
        return ""
    }
    at = skip_blanks(t, at + 1, first)
    if (!is_word(t, at, "define")) {
        return ""
    }
    let name_at = skip_blanks(t, at + 6, first)
    var name_end = name_at
    while (name_end < first && (is_alnum(int(t[name_end])) || int(t[name_end]) == '_')) {
        name_end++
    }
    if (skip_blanks(t, name_end, first) != first) {
        return ""
    }
    let after = skip_blanks(t, stop, length(t))
    if (after < length(t) && int(t[after]) != '\n') {
        return ""
    }
    return slice(t, name_at, name_end)
}

// whether the line of `t` starting at `at` continues the line above it (a `\` before the newline)
def private continues_line(t : array<uint8>#; at : int) : bool {
    var prev = at - 2
    if (prev >= 0 && int(t[prev]) == '\r') {
        prev--
    }
    return at >= 1 && prev >= 0 && int(t[prev]) == '\\'
}

// the first byte of `t` from `at` (below `stop`) that is no blank, comment or line continuation
def private skip_blanks(t : array<uint8>#; at, stop : int) : int {
    var i = at
    while (i < stop) {
        let c = int(t[i])
        if (c == ' ' || c == '\t' || c == '\r') {
            i++
        } elif (c == '\\' && i + 1 < stop && int(t[i + 1]) == '\n') {
            i += 2
        } elif (c == '\\' && i + 2 < stop && int(t[i + 1]) == '\r' && int(t[i + 2]) == '\n') {
            i += 3
        } elif (c == '/' && i + 1 < stop && int(t[i + 1]) == '*') {
            i += 2
            while (i + 1 < stop && !(int(t[i]) == '*' && int(t[i + 1]) == '/')) {
                i++
            }
            i = min(i + 2, stop)
        } elif (c == '/' && i + 1 < stop && int(t[i + 1]) == '/') {
            while (i < stop && int(t[i]) != '\n') {
                i++
            }
        } else {
            return i
        }
    }
    return stop
}

// whether `t` spells `word` at `at`, no identifier byte after it
def private is_word(t : array<uint8>#; at : int; word : string) : bool {
    let n = length(word)
    if (at + n > length(t) || (at + n < length(t) && (is_alnum(int(t[at + n])) || int(t[at + n]) == '_'))) {
        return false
    }
    var same = true
    peek_data(word) $(w) {
        for (i in range(n)) {
            same = same && t[at + i] == w[i]
        }
    }
    return same
}

// one past the offset location `at` expands from, its own where no macro made it
def private expansion_at(at : JsonValue?) : int64 {
    let e = at?["expansionLoc"]
    return (e != null ? e?["offset"] ?? -1l : at?["offset"] ?? -1l) + 1l
}

def dump_expr(var d : Dumper; js : JsonValue?) : CirExpr? {
    let kind = node_kind(js)
    // a wrapper clang adds spans its operand's range exactly: the operand's parent is the
    // wrapper's
    let wrapper = kind == "ImplicitCastExpr" || kind == "ConstantExpr"
    var offset = -1l
    var name = wrapper ? "" : macro_expansion(d, js, offset)
    // `#define X 1 + 2` in `X * 3`: the `1` expands from `X` whole, but its parent `1 + 2 * 3`
    // starts in that expansion too, so `X` names no node there; a parent sharing an end is
    // the node's own context only where the body is one operand (`8`, `(...)`, `f(...)`)
    if (!empty(name) && (d.parent_begin == offset + 1l || d.parent_end == offset + 1l) && !atomic_body(d, js, name)) {
        name = ""
    }
    // a macro inside another one's expansion names its own node (`#define POS_B (POS_A + 1)`)
    let nested = wrapper || !empty(name) ? "" : nested_macro(d, js)
    let outer_begin = d.parent_begin
    let outer_end = d.parent_end
    if (!wrapper) {
        d.parent_begin = expansion_at(js?["range"]?["begin"])
        d.parent_end = expansion_at(js?["range"]?["end"])
    }
    let outer = d.macro_in
    if (!empty(name)) {
        d.macro_in = offset + 1l
    }
    let pending = d.fold_pending
    var x = dump_expr_node(d, js)
    if (x != null && !empty(d.static_var)) {
        x = static_fold(d, js, x, pending)
    } elif (x != null && !empty(d.current_fn)) {
        x = read_fold(d, js, x)
        if (!d.fp_constrained) {
            x = invalid_operation_fold(d, x)
        }
    }
    d.macro_in = outer
    d.parent_begin = outer_begin
    d.parent_end = outer_end
    if (x != null && !empty(name)) {
        x.macro = name
    } elif (x != null && !empty(nested)) {
        x.macro = nested
    }
    if (x != null && !wrapper) {
        let key = unsafe(reinterpret<uint64>(js))
        get(d.fn_macros.fn_marks, key) $(uses) {
            // a node collapsed through its parentheses already holds its inner node's marks, an
            // expansion inside this one: this node's go first, outermost first
            var own := uses
            for (u in x.fn_macro) {
                own |> push_clone(u)
            }
            delete x.fn_macro
            x.fn_macro <- own
        }
        get(d.fn_macros.arg_marks, key) $(args) {
            x.macro_args |> push_from(args)
        }
    }
    if (x != null && !empty(d.condition_folds)) {
        x = condition_fold(d, js, x)
    }
    return x
}

// a reference: an enumerator, a library function's value through its wrapper (`library_value`),
// or a declaration by the name it is bound to
def private dump_decl_ref(var d : Dumper; js : JsonValue?; t : int; at : CirLoc) : CirExpr? {
    if ((js?["referencedDecl"]?["kind"] ?? "") == "EnumConstantDecl") {
        let item = js?["referencedDecl"]?["name"] ?? ""
        let ref = d.enum_ref_by_loc?[node_instance_key(d, d.enum_ref_instances, "enum constant reference", js, at)] ?? ClangEnumRef()
        if (ref.item != item) {
            fail(d, "enum constant `{item}`: libclang reports no reference at this location", at)
            return null
        }
        let owner = ref_enum_type(d, ref, at)
        if (owner < 0) {
            return null
        }
        return new CirExpr(e = "enum_ref", t = t, enum_t = owner, item = item)
    }
    let referenced = js?["referencedDecl"]?["name"] ?? ""
    if (!d.dumping_callee && (js?["referencedDecl"]?["kind"] ?? "") == "FunctionDecl" && key_exists(d.library_results, referenced)) {
        return library_value(d, referenced, t, at)
    }
    return new CirExpr(e = "ref", t = t, name = bound_name(d, js?["referencedDecl"]), vol = is_volatile_spelling(js))
}

// the nodes whose value is their one child's
let VALUE_WRAPPERS <- {"ParenExpr", "ConstantExpr", "PredefinedExpr", "ExprWithCleanups", "MaterializeTemporaryExpr"}

def private dump_expr_node(var d : Dumper; js : JsonValue?) : CirExpr? {
    let at = loc_of(d, js)
    let kind = node_kind(js)
    if (key_exists(VALUE_WRAPPERS, kind)) {
        // clang wraps a constant item of a file-scope initializer in `ConstantExpr`, whose
        // value is its child's; `__func__` and `__PRETTY_FUNCTION__` are a `PredefinedExpr` over
        // the string literal of the function's name; a member of a record a call returns
        // (`f().a`) reads a `MaterializeTemporaryExpr` of the call under an `ExprWithCleanups`
        // that ends the full expression, both their child's value in C
        if (child_count(js) == 0) {
            fail(d, "empty parentheses", at)
            return null
        }
        var inner = child_expr(d, js?["inner"], 0)
        if (inner != null && kind == "ParenExpr") {
            // the source's own parentheses all count; a macro body's only around a shift or a
            // bitwise operator, whose precedence against its neighbours a reader misreads
            // (`((t) | ((v) << 4))`), not around an argument, a unary or a comparison
            inner.paren = !is_present(js?["range"]?["begin"]?["expansionLoc"]) || (inner.e == "bin" && key_exists(BIT_OPS, inner.op))
        }
        return inner
    }
    d.expr_key = empty(d.shared_tags) && empty(d.shared_typedefs) ? "" : "{d.current_fn}|{begin_key(d, js)}"
    d.expr_node = js?["id"] ?? ""
    d.type_operand = kind == "VAArgExpr"
    d.member_record = member_of(d, js)
    let t = node_type(d, js, at)
    d.member_record = -1
    d.type_operand = false
    d.expr_key = ""
    d.expr_node = ""
    if (t < 0) {
        return null
    }
    if (kind == "IntegerLiteral" || kind == "CharacterLiteral" || kind == "FloatingLiteral" || kind == "StringLiteral") {
        return dump_literal(d, js, kind, t, at)
    }
    if (kind == "DeclRefExpr") {
        return dump_decl_ref(d, js, t, at)
    }
    if (kind == "ImplicitCastExpr" || kind == "CStyleCastExpr") {
        return dump_cast(d, js, t, at)
    }
    if (kind == "UnaryOperator") {
        return marked_volatile(dump_unary(d, js, t, at), js)
    }
    if (kind == "BinaryOperator" || kind == "CompoundAssignOperator") {
        return dump_binary(d, js, t, at)
    }
    if (kind == "ConditionalOperator") {
        return dump_conditional(d, js, t, at)
    }
    if (kind == "CallExpr") {
        return dump_call(d, js, t, at)
    }
    if (kind == "ArraySubscriptExpr") {
        return marked_volatile(dump_subscript(d, js, t, at), js)
    }
    if (kind == "MemberExpr") {
        return marked_volatile(dump_member(d, js, t, at), js)
    }
    if (kind == "InitListExpr") {
        return dump_init_list(d, js, t, at)
    }
    if (kind == "CompoundLiteralExpr") {
        return dump_compound_literal(d, js, t, at)
    }
    if (key_exists(TYPE_OPERATOR_KINDS, kind)) {
        return dump_type_operator(d, js, kind, t, at)
    }
    if (kind == "TypeTraitExpr") {
        return dump_folded(d, js, t, at, TYPES_COMPATIBLE)
    }
    if (kind == "ChooseExpr") {
        return dump_choose(d, js, at)
    }
    fail(d, "unsupported expression `{kind}`", at)
    return null
}

// whether clang's spelling of node `js`'s type is volatile at the top level: `volatile int`,
// `int *volatile`, `void (*volatile)(char *)`, a typedef through its desugared spelling; the
// qualifier of a pointer's pointee (`volatile int *`) and of a function type's parameter
// (`void (*)(int *volatile)`) is not the node's own
def is_volatile_spelling(js : JsonValue?) : bool {
    let ty = js?["type"]
    let desugared = ty?["desugaredQualType"] ?? ""
    return own_volatile(empty(desugared) ? ty?["qualType"] ?? "" : desugared)
}

// whether type spelling `spelled` qualifies its own top level `volatile`: the qualifiers after the
// last `*` of the innermost declarator group (`(*volatile)` of `int (*volatile)(int *)`), the
// part before an array's bounds, or the specifiers when no `*` is left. clang's name of an
// anonymous record (`struct (unnamed struct at x.c:3:10)`) is no group, and a function type's
// own qualifiers are its return value's, never the function's
def own_volatile(spelled : string) : bool {
    var lo = 0
    var hi = length(spelled)
    var of_function = false
    peek_data(spelled) $(bytes) {
        var open = first_group(bytes, lo, hi)
        while (open >= 0) {
            let close = group_end(bytes, open, hi)
            let paren = int(bytes[open]) == '('
            if (paren && close > open && names_record(spelled, lo, open)) {
                open = first_group(bytes, close + 1, hi)
            } elif (paren && close > open && opens_pointer(bytes, open + 1, close)) {
                lo = open + 1
                hi = close
                open = first_group(bytes, lo, hi)
            } else {
                of_function = paren
                hi = open
                open = -1
            }
        }
    }
    if (of_function) {
        return false
    }
    let own = slice(spelled, lo, hi)
    let star = rfind(own, "*")
    for (word in split(star < 0 ? own : slice(own, star + 1), " ")) {
        if (word == "volatile") {
            return true
        }
    }
    return false
}

// the first `(` or `[` of `bytes` in `[lo, hi)`, -1 for none
def private first_group(bytes : array<uint8>#; lo, hi : int) : int {
    for (i in range(lo, hi)) {
        let c = int(bytes[i])
        if (c == '(' || c == '[') {
            return i
        }
    }
    return -1
}

// the index of the bracket closing the one at `open` in `bytes` before `hi`, -1 when unbalanced
def private group_end(bytes : array<uint8>#; open, hi : int) : int {
    var depth = 0
    for (i in range(open, hi)) {
        let c = int(bytes[i])
        if (c == '(' || c == '[') {
            depth++
        } elif (c == ')' || c == ']') {
            depth--
            if (depth == 0) {
                return i
            }
        }
    }
    return -1
}

// whether the text of `spelled` in `[lo, open)` ends in `struct `, `union ` or `enum `: the group
// at `open` is clang's name of an anonymous record, no declarator
def private names_record(spelled : string; lo, open : int) : bool {
    let before = slice(spelled, lo, open)
    return ends_with(before, "struct ") || ends_with(before, "union ") || ends_with(before, "enum ")
}

// whether the first character of `bytes` in `[lo, hi)` past the spaces is a `*`: a declarator
// group, where a parameter list starts with a type
def private opens_pointer(bytes : array<uint8>#; lo, hi : int) : bool {
    for (i in range(lo, hi)) {
        let c = int(bytes[i])
        if (c != ' ') {
            return c == '*'
        }
    }
    return false
}

// `x` marked volatile when it is an lvalue node of a volatile-qualified type
def private marked_volatile(var x : CirExpr?; js : JsonValue?) : CirExpr? {
    if (x != null && (x.e == "member" || x.e == "index" || (x.e == "un" && x.op == "deref"))) {
        x.vol = is_volatile_spelling(js)
    }
    return x
}

let TYPE_OPERATOR_KINDS <- {"UnaryExprOrTypeTraitExpr", "OffsetOfExpr", "VAArgExpr"}

// the expressions the language spells as operators over a type: `sizeof`, `offsetof`, `va_arg`
def private dump_type_operator(var d : Dumper; js : JsonValue?; kind : string; t : int; at : CirLoc) : CirExpr? {
    if (kind == "UnaryExprOrTypeTraitExpr") {
        return dump_sizeof(d, js, t, at)
    }
    if (kind == "OffsetOfExpr") {
        return dump_offsetof(d, js, t, at)
    }
    // clang gives a `VAArgExpr` its list as the one child
    var list = child_expr(d, js?["inner"], 0)
    if (list == null) {
        return null
    }
    return new CirExpr(e = "va_arg", t = t, list = list, arg_t = t)
}

let EXPR_KINDS <- {"IntegerLiteral", "CharacterLiteral", "FloatingLiteral", "StringLiteral", "DeclRefExpr", "ImplicitCastExpr", "CStyleCastExpr", "UnaryOperator", "BinaryOperator", "CompoundAssignOperator", "ConditionalOperator", "CallExpr", "ArraySubscriptExpr", "UnaryExprOrTypeTraitExpr", "ParenExpr", "MemberExpr", "InitListExpr", "OffsetOfExpr", "VAArgExpr", "CompoundLiteralExpr", "ExprWithCleanups", "TypeTraitExpr", "ChooseExpr"}

// an optional slot of a statement: clang spells an absent one as `{}`
// a selection or iteration statement's substatement: a block of its own (C99 6.8.4p3, 6.8.5p5),
// so a tag its operands define ends with it
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#unwalked-records")]
def private slot_stmt(var d : Dumper; kids : JsonValue?; idx : int; var ok : bool&) : CirStmt? {
    let node = (kids as _array)[idx]
    if (!is_present(node) || empty(node_kind(node))) {
        return null
    }
    d.tag_scopes |> emplace(table<string; int>())
    if (!key_exists(SCOPE_STMTS, node_kind(node))) {
        open_unwalked_tags(d, node)
    }
    var st = dump_stmt(d, node)
    d.tag_scopes |> pop()
    if (st == null) {
        ok = false
    }
    return st
}

def private slot_expr(var d : Dumper; kids : JsonValue?; idx : int; var ok : bool&) : CirExpr? {
    let node = (kids as _array)[idx]
    if (!is_present(node) || empty(node_kind(node))) {
        return null
    }
    var e = dump_expr(d, node)
    if (e == null) {
        ok = false
    }
    return e
}

// `want` when no hoisted static, file-scope name of the unit, or parameter or local of the
// function takes it, else `<want>1` and up
def private free_fn_name(d : Dumper; want : string) : string {
    var name = want
    var n = 1
    while (key_exists(d.hoisted_names, name) || key_exists(d.file_scope_names, name) || key_exists(d.fn_all_locals, name)) {
        name = "{want}{n}"
        n++
    }
    return name
}

// the C-IR name of a parameter or local: its own, or a free one when a block-scope `extern` or
// prototype of the function names it, since that declaration's references spell the
// program-wide name and must not bind to the local
def private local_name(var d : Dumper; c_name : string) : string {
    if (!key_exists(d.fn_extern_names, c_name)) {
        return c_name
    }
    let name = free_fn_name(d, c_name)
    d.fn_all_locals |> insert(name)
    return name
}

// a block-scope `extern` declaration or function prototype declares the program-wide entity: one
// declared before binds to that declaration (one outside the program by its file-scope name, as a
// reference does), and the first is the unit-level declaration it would be at file scope, placed
// before the function
def private dump_block_extern(var d : Dumper; js : JsonValue?) : bool {
    let previous = js?["previousDecl"] ?? ""
    if (key_exists(d.library_decls, previous) && !has_child_kind(js, "BuiltinAttr")) {
        fail(d, "`{js?["name"] ?? ""}` redeclared in a block with another type than the C library's is not lowered (C99 6.2.7)", loc_of(d, js))
        return false
    }
    if (!empty(previous)) {
        d.decl_names[js?["id"] ?? ""] = d.decl_names?[previous] ?? linkage_name(d, js?["name"] ?? "")
        return true
    }
    var cd = dump_decl(d, js)
    if (cd == null) {
        return false
    }
    d.tu.decls |> push(cd)
    return true
}

// a local `static` is a module global named `<fn>_<name>` (docs/c-feature-matrix.md section 2):
// the dumper hoists it into `decls` with `from_func` and the body refers to the hoisted name
def private hoist_static(var d : Dumper; js : JsonValue?; at : CirLoc; t : int) : bool {
    let c_name = js?["name"] ?? ""
    // `<fn>_<name>` first, numbered past another hoisted static, a file-scope name of the unit and
    // a parameter or local of the function
    let hoisted = free_fn_name(d, "{d.current_fn}_{c_name}")
    d.hoisted_names |> insert(hoisted)
    d.decl_names[js?["id"] ?? ""] = hoisted
    var ok = true
    let init = initializer_of(d, js, at, t, false, ok)
    if (!ok) {
        return false
    }
    var g = new CirDecl(k = "global", name = hoisted, c_name = c_name, t = t, is_static = true, from_func = d.current_fn, loc = at)
    if (!enum_dims(d, node_key(d, js), t, at, g.dims)) {
        delete_decl(g)
        return false
    }
    if (init >= 0) {
        g.init = dump_static_initializer(d, js, init, t)
        if (g.init == null) {
            delete_decl(g)
            return false
        }
    }
    d.tu.decls |> push(g)
    return true
}

def private dump_var(var d : Dumper; js : JsonValue?; at : CirLoc) : CirStmt? {
    let spelling = type_spelling(d, js?["type"])
    if (has_variable_dimension(spelling) && find(spelling, "(") < 0) {
        // the declaration as C spells it, the name before the first bracket
        let open = find(spelling, "[")
        fail(d, "`{strip(slice(spelling, 0, open))} {js?["name"] ?? ""}{slice(spelling, open)}`: a variable-length array is not lowered (out of scope in v1)", at)
        return null
    }
    d.decl_key = empty(d.shared_tags) || empty(d.tag_scopes) ? "" : begin_key(d, js)
    let t = node_type(d, js, at)
    d.decl_key = ""
    if (t < 0) {
        return null
    }
    if ((js?["storageClass"] ?? "") == "static") {
        if (!hoist_static(d, js, at, t)) {
            return null
        }
        return new CirStmt(s = "null", loc = at)
    }
    if ((js?["storageClass"] ?? "") == "extern") {
        return dump_block_extern(d, js) ? new CirStmt(s = "null", loc = at) : null
    }
    var ok = true
    let init = initializer_of(d, js, at, t, true, ok)
    if (!ok) {
        return null
    }
    var st = new CirStmt(s = "decl", name = local_name(d, js?["name"] ?? ""), t = t, loc = at)
    d.decl_names[js?["id"] ?? ""] = st.name
    if (!enum_dims(d, node_key(d, js), t, at, st.dims)) {
        delete_stmt(st)
        return null
    }
    if (init >= 0) {
        st.init = dump_local_initializer(d, js, init, t)
        if (st.init == null) {
            delete_stmt(st)
            return null
        }
    }
    return st
}

// a GotoStmt names its label by declaration id, and a label may follow its goto, so a
// function's labels are read before its body
def private collect_labels(var d : Dumper; js : JsonValue?) {
    if (node_kind(js) == "LabelStmt") {
        d.label_names[js?["declId"] ?? ""] = js?["name"] ?? ""
    }
    for (idx in range(child_count(js))) {
        collect_labels(d, (js?["inner"] as _array)[idx])
    }
}

// the variables of one DeclStmt, each as its own `decl` (or hoisted when static)
def private dump_decl_stmt(var d : Dumper; js : JsonValue?; var into : array<CirStmt?>) : bool {
    loc_of(d, js)
    let vars = js?["inner"]
    into |> reserve(length(into) + child_count(js))
    for (vidx in range(child_count(js))) {
        let v = (vars as _array)[vidx]
        if (node_kind(v) == "RecordDecl" || node_kind(v) == "EnumDecl" || node_kind(v) == "TypedefDecl") {
            d.lone_tag_decl = child_count(js) == 1
            let ok = dump_type_decl(d, v)
            d.lone_tag_decl = false
            if (!ok) {
                return false
            }
            continue
        }
        if (node_kind(v) == "FunctionDecl") {
            if (!dump_block_extern(d, v)) {
                return false
            }
            continue
        }
        // clang has checked a `_Static_assert`: it leaves nothing to run
        if (node_kind(v) == "StaticAssertDecl") {
            continue
        }
        if (node_kind(v) != "VarDecl") {
            fail(d, "unsupported local declaration `{node_kind(v)}`", loc_of(d, v))
            return false
        }
        var vs = dump_var(d, v, loc_of(d, v))
        if (vs == null) {
            return false
        }
        into |> push(vs)
    }
    return true
}

// a tag a statement `stmt` defines outside a declaration statement, in a `typeof`'s or a `sizeof`'s
// operand, hides an outer definition of its tag from the statement to the end of the innermost
// block holding the definition (`SCOPE_STMTS`, a substatement), as `anchor_type` does for a
// declaration statement's
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#unwalked-records")]
def private open_unwalked_tags(var d : Dumper; stmt : JsonValue?) {
    let first_at = expansion_of(stmt?["range"]?["begin"])
    let file = canonical_file(d, first_at?["file"] ?? "")
    let first = first_at?["offset"] ?? -1l
    let last_at = expansion_of(stmt?["range"]?["end"])
    let last = last_at?["offset"] ?? -1l
    for (at in d.unwalked_at) {
        let rec & = unsafe(d.records[at.ridx])
        if (at.file == file && at.offset >= first && at.offset <= last && !rec.prototype_scope && key_exists(d.shared_tags, rec.c_spelling) && !in_inner_scope(stmt, at.offset)) {
            d.tag_scopes[length(d.tag_scopes) - 1][rec.c_spelling] = at.ridx
        }
    }
}

// a range bound's expansion site, its own for a bound no macro produced
def private expansion_of(at : JsonValue?) : JsonValue const? => is_present(at?["expansionLoc"]) ? at?["expansionLoc"] : at

// the statements that are blocks (C99 6.8.2, 6.8.4p3, 6.8.5p5): each opens its own tag scope
let private SCOPE_STMTS <- {"CompoundStmt", "ForStmt", "IfStmt", "WhileStmt", "DoStmt", "SwitchStmt"}

// whether child `idx` of a node of kind `kind` is a selection or iteration statement's
// substatement, a block of its own
def private is_substatement(kind : string; idx : int) : bool => (kind == "IfStmt" && idx >= 1) || (kind == "DoStmt" && idx == 0) || (kind == "ForStmt" && idx == 4) || ((kind == "WhileStmt" || kind == "SwitchStmt") && idx == 1)

// whether expansion offset `offset` lies in a block below node `js` (`SCOPE_STMTS`, a
// substatement), which opens its own tag scope
def private in_inner_scope(js : JsonValue?; offset : int64) : bool {
    let kids = js?["inner"]
    if (!(kids is _array)) {
        return false
    }
    for (idx, kid in count(), kids as _array) {
        let kind = node_kind(kid)
        if (key_exists(SCOPE_STMTS, kind) || is_substatement(node_kind(js), idx)) {
            let first_at = expansion_of(kid?["range"]?["begin"])
            let last_at = expansion_of(kid?["range"]?["end"])
            if (offset >= (first_at?["offset"] ?? -1l) && offset <= (last_at?["offset"] ?? -1l)) {
                return true
            }
        }
        if (in_inner_scope(kid, offset)) {
            return true
        }
    }
    return false
}

// a block: its tag scope open while its statements are dumped
def private dump_compound(var d : Dumper; js : JsonValue?; at : CirLoc) : CirStmt? {
    d.tag_scopes |> emplace(table<string; int>())
    var st = dump_block(d, js, at)
    d.tag_scopes |> pop()
    return st
}

def private dump_block(var d : Dumper; js : JsonValue?; at : CirLoc) : CirStmt? {
    let kids = js?["inner"]
    let nkids = child_count(js)
    var st = new CirStmt(s = "compound", loc = at)
    st.body |> reserve(nkids)
    for (idx in range(nkids)) {
        let child = (kids as _array)[idx]
        if (!key_exists(SCOPE_STMTS, node_kind(child))) {
            open_unwalked_tags(d, child)
        }
        if (node_kind(child) == "DeclStmt") {
            if (!dump_decl_stmt(d, child, st.body)) {
                delete_stmt(st)
                return null
            }
            continue
        }
        if (key_exists(MARKER_KINDS, node_kind(child))) {
            if (!dump_case(d, child, st.body)) {
                delete_stmt(st)
                return null
            }
            continue
        }
        var cs = dump_stmt(d, child)
        if (cs == null) {
            delete_stmt(st)
            return null
        }
        st.body |> push(cs)
    }
    return st
}

// if, while and do share the shape: a condition and a body, in one of two orders
def private dump_loop_or_if(var d : Dumper; js : JsonValue?; kind : string; at : CirLoc) : CirStmt? {
    let kids = js?["inner"]
    let nkids = child_count(js)
    var ok = true
    var st = new CirStmt(s = kind == "IfStmt" ? "if" : kind == "WhileStmt" ? "while" : "do", loc = at)
    if (kind == "DoStmt") {
        st.body_s = slot_stmt(d, kids, 0, ok)
        st.cond = nkids > 1 ? slot_expr(d, kids, 1, ok) : null
    } else {
        st.cond = slot_expr(d, kids, 0, ok)
        var body = nkids > 1 ? slot_stmt(d, kids, 1, ok) : null
        if (kind == "IfStmt") {
            st.then_s = body
            st.else_s = nkids > 2 ? slot_stmt(d, kids, 2, ok) : null
        } else {
            st.body_s = body
        }
    }
    let has_body = kind == "IfStmt" ? st.then_s != null : st.body_s != null
    if (!ok || st.cond == null || !has_body) {
        fail(d, "{st.s} without a condition or a body", at)
        delete_stmt(st)
        return null
    }
    return st
}

def private dump_for(var d : Dumper; js : JsonValue?; at : CirLoc) : CirStmt? {
    let kids = js?["inner"]
    if (child_count(js) != 5) {
        fail(d, "for with {child_count(js)} slots", at)
        return null
    }
    var ok = true
    var st = new CirStmt(s = "for", loc = at)
    let init = (kids as _array)[0]
    if (is_present(init) && node_kind(init) == "DeclStmt") {
        var init_block = new CirStmt(s = "compound", loc = loc_of(d, init))
        ok = dump_decl_stmt(d, init, init_block.body)
        st.init_s = init_block
    } elif (is_present(init) && !empty(node_kind(init))) {
        var e = slot_expr(d, kids, 0, ok)
        if (e != null) {
            st.init_s = new CirStmt(s = "expr", e = e, loc = loc_of(d, init))
        }
    }
    st.cond = slot_expr(d, kids, 2, ok)
    st.inc = slot_expr(d, kids, 3, ok)
    st.body_s = slot_stmt(d, kids, 4, ok)
    if (!ok || st.body_s == null) {
        fail(d, "for without a body", at)
        delete_stmt(st)
        return null
    }
    return st
}

let LEAF_STMTS <- {"NullStmt" => "null", "BreakStmt" => "break", "ContinueStmt" => "continue"}

// the GNU statement forms: an asm statement and a statement that carries attributes
let GNU_STMT_KINDS <- {"GCCAsmStmt", "AttributedStmt"}

// an asm statement: a compiler barrier is the empty statement; any other fails closed with the
// reason the libclang pass gave it
[arch(at="ARCHITECTURE_DUMPER.md#attributes-and-asm")]
def private dump_asm(var d : Dumper; js : JsonValue?; at : CirLoc) : CirStmt? {
    let key = node_key(d, js)
    if (!key_exists(d.asm_by_loc, key)) {
        fail(d, "inline asm: libclang reports no statement at this location", at)
        return null
    }
    let reason = d.asm_by_loc?[key] ?? ""
    if (empty(reason)) {
        return new CirStmt(s = "null", loc = at)
    }
    fail(d, reason, at)
    return null
}

def private dump_gnu_stmt(var d : Dumper; js : JsonValue?; kind : string; at : CirLoc) : CirStmt? =>
    kind == "GCCAsmStmt" ? dump_asm(d, js, at) : dump_attributed(d, js, at)

// a statement that carries attributes (`__attribute__((fallthrough));`, `[[fallthrough]];`) is
// its statement: `check_attributes` judged the attributes with the declaration around it
def private dump_attributed(var d : Dumper; js : JsonValue?; at : CirLoc) : CirStmt? {
    for (idx in range(child_count(js))) {
        let kid = (js?["inner"] as _array)[idx]
        if (!(node_kind(kid) |> ends_with("Attr"))) {
            return dump_stmt(d, kid)
        }
    }
    fail(d, "an attributed statement without a statement", at)
    return null
}

// the attributes the dumper drops, each changing nothing a das run observes: optimizer and
// inlining hints, diagnostics, a symbol's visibility or section, a defined symbol's weakness,
// `mode`, whose type clang has already given the declaration, and `may_alias`, since das has no
// strict-aliasing rule for it to relax; `noclone`, `noipa`, `optimize` and
// `scalar_storage_order` reach no node at all, clang ignoring them
let DROPPED_ATTRIBUTES <- {"NoInlineAttr", "UnusedAttr", "UsedAttr", "C11NoReturnAttr", "ConstAttr", "PureAttr", "AlwaysInlineAttr", "NoThrowAttr", "ColdAttr", "HotAttr", "VisibilityAttr", "FormatAttr", "NonNullAttr", "RestrictAttr", "WarnUnusedResultAttr", "DeprecatedAttr", "WeakAttr", "MayAliasAttr", "SectionAttr", "LeafAttr", "NoInstrumentFunctionAttr", "AllocSizeAttr", "ReturnsNonNullAttr", "NoDebugAttr", "FallThroughAttr", "GNUInlineAttr", "CXX11NoReturnAttr", "ModeAttr"}

// `musttail` on a `return f(...)`: the call converts as a plain call whose value the function
// returns, which computes the same value but guarantees no tail call, so each such call takes
// stack until the chain returns (wasm3's threaded ops)
let TAIL_CALL_ATTRIBUTES <- {"MustTailAttr"}

// the attributes the conversion reads: `aligned` (the typedef pass, the record layout check)
// and `packed`, `#pragma pack` and `ms_struct` (clang's record layout, which the layout law
// places or the sidecar marshals)
let READ_ATTRIBUTES <- {"AlignedAttr", "PackedAttr", "MaxFieldAlignmentAttr", "MSStructAttr"}

//! An attribute's spelling from its node kind, a word break before each capital that follows no
//! capital: `TransparentUnionAttr` is `transparent_union`, `CXX11NoReturnAttr` `cxx11_no_return`.
def attribute_spelling(kind : string) : string {
    let base = kind |> ends_with("Attr") ? slice(kind, 0, length(kind) - 4) : kind
    return build_string() $(writer) {
        var after_capital = true
        for (ch in base) {
            let capital = ch >= 'A' && ch <= 'Z'
            if (capital) {
                if (!after_capital) {
                    writer |> write_char('_')
                }
                writer |> write_char(ch - 'A' + 'a')
            } else {
                writer |> write_char(ch)
            }
            after_capital = capital
        }
    }
}

// every attribute a program declaration carries, at any depth (a local's, a field's, a
// statement's), against the deliberate lists: one clang wrote itself (`implicit`) or carried
// from an earlier declaration (`inherited`) was judged there or is the library's; a dropped one
// passes, `weak` only on a name the program defines; any other fails the conversion naming it
[arch(at="ARCHITECTURE_DUMPER.md#attributes-and-asm")]
def private check_attributes(var d : Dumper; js : JsonValue?; owner : string = "") : bool {
    let kind = node_kind(js)
    if (kind == "VarDecl" || kind == "FunctionDecl") {
        return false if (!check_section(d, js, empty(owner)))
    }
    if (kind |> ends_with("Attr") && !(js?["implicit"] ?? false) && !(js?["inherited"] ?? false)) {
        let dropped = key_exists(DROPPED_ATTRIBUTES, kind) && (kind != "WeakAttr" || key_exists(d.defined_names, owner))
        if (!dropped && !key_exists(READ_ATTRIBUTES, kind) && !key_exists(TAIL_CALL_ATTRIBUTES, kind)) {
            let what = kind == "WeakAttr" ? "`weak` on `{owner}`, which the unit never defines," : "the attribute `{attribute_spelling(kind)}`"
            fail(d, "{what} is not lowered (the dumper drops only the attributes that change nothing for a run)", loc_of(d, js))
            return false
        }
    }
    let name = kind |> ends_with("Decl") ? js?["name"] ?? owner : owner
    for (idx in range(child_count(js))) {
        if (!check_attributes(d, (js?["inner"] as _array)[idx], name)) {
            return false
        }
    }
    return true
}

// a `section` declaration `js` writes (`file_scope` at the unit's level) naming a section the
// target's C runtime calls through at startup or exit fails the conversion at the attribute, the
// call lost, where clang places and emits the declaration: a file-scope one only when no later
// declaration writes another `section`, a file-scope static only when a declaration marks it `used`
// or the unit odr-uses it (`unemitted_names`), at -O0 as at -O2; a `#pragma clang section` the
// declaration falls under with no `section` of its own fails alike at the pragma
[arch(at="ARCHITECTURE_DUMPER.md#attributes-and-asm")]
def private check_section(var d : Dumper; js : JsonValue?; file_scope : bool) : bool {
    let msvc = is_msvc(d.tu.target)
    let name_of = js?["name"] ?? ""
    // a declaration that defines nothing places nothing: an `extern` one with no initializer, a
    // function's with no body, unless (at file scope) another declaration in the unit defines it
    let declares = (node_kind(js) == "VarDecl" && (js?["storageClass"] ?? "") == "extern" && !is_present(js?["init"])) || (node_kind(js) == "FunctionDecl" && !has_child_kind(js, "CompoundStmt"))
    let emitted = file_scope ? key_exists(d.defined_names, name_of) && !key_exists(d.unemitted_names, name_of) : !declares
    let placed = !file_scope || (d.section_decl_of?[name_of] ?? "") == node_key(d, js)
    var sectioned = false
    for (idx in range(child_count(js))) {
        let attr = (js?["inner"] as _array)[idx]
        sectioned ||= node_kind(attr) == "SectionAttr"
        continue if (node_kind(attr) != "SectionAttr" || (attr?["inherited"] ?? false))
        if (attr?["implicit"] ?? false) {
            let unwritten = !file_scope || !key_exists(d.section_decl_of, name_of)
            return false if (node_kind(js) == "VarDecl" && emitted && unwritten && !check_segment_pragma(d, js, attr))
            continue
        }
        let key = node_key(d, js)
        // a name no printed spelling gives converts as main does, which drops the attribute
        continue if (!key_exists(d.section_by_decl, key))
        let name = d.section_by_decl?[key] ?? ""
        if (startup_section_name(name, msvc) && emitted && placed) {
            fail(d, "the attribute 'section', which acts outside the C-IR, is not lowered (the C runtime calls through the section '{name}' at startup or exit, a call the converted program would lose)", loc_of(d, attr))
            return false
        }
    }
    return true if (sectioned || !emitted)
    for (idx in range(child_count(js))) {
        let attr = (js?["inner"] as _array)[idx]
        let kind = node_kind(attr)
        continue if (!starts_with(kind, "PragmaClang") || !ends_with(kind, "SectionAttr"))
        let keyword = to_lower(slice(kind, 11, length(kind) - 11))
        var name = ""
        let read = pragma_section_name(d, attr, keyword, name) || dumped_section_name(d, js, kind, name)
        return false if (!empty(d.error))
        if (read && startup_section_name(name, msvc)) {
            fail(d, "`{name_of}`: the section '{name}' a `#pragma clang section` gives it, which acts outside the C-IR, is not lowered (the C runtime calls through the section '{name}' at startup or exit, a call the converted program would lose)", loc_of(d, attr))
            return false
        }
    }
    return true
}

// an object an msvc `#pragma data_seg`, `bss_seg` or `const_seg` places, whose implicit `section`
// attribute `attr` is the pragma's: a section the C runtime calls through at startup or exit fails
// the conversion at the pragma, the name read from clang's text dump; a function's (`code_seg`)
// places code, no pointer, and is not checked
[arch(at="ARCHITECTURE_DUMPER_SECTIONS.md#msvc-segments")]
def private check_segment_pragma(var d : Dumper; js : JsonValue?; attr : JsonValue?) : bool {
    var name = ""
    let read = dumped_section_name(d, js, "SectionAttr", name)
    return false if (!empty(d.error))
    if (read && startup_section_name(name, is_msvc(d.tu.target))) {
        fail(d, "`{js?["name"] ?? ""}`: the section '{name}' a `#pragma data_seg`, `bss_seg` or `const_seg` gives it, which acts outside the C-IR, is not lowered (the C runtime calls through the section '{name}' at startup or exit, a call the converted program would lose)", loc_of(d, attr))
        return false
    }
    return true
}

// the section `name` clang's text dump gives declaration `decl`'s implicit attribute of `kind`
// (`PragmaClangDataSectionAttr`, ...), for a pragma whose operands give the dumper no name (a
// `_Pragma(#x)` of a macro argument, a pasted operand or operator); clang runs once per unit, with
// the JSON dump's flags, on the first such attribute; false where the dump gives no name there
[arch(at="ARCHITECTURE_DUMPER_SECTIONS.md#dumped-section-names")]
def private dumped_section_name(var d : Dumper; decl : JsonValue?; kind : string; var name : string&) : bool {
    if (d.text_dumps == 0) {
        d.text_dumps++
        var out : string
        let rc = run_and_capture(d.text_dump_args, out, 120.0)
        if (rc != 0) {
            d.error = "clang exited {rc}:\n{clang_text(d.clang_names, out)}"
            return false
        }
        read_text_sections(d, out)
        unsafe(delete_string(out))
    }
    let given = decl?["loc"]
    let at = is_present(given?["spellingLoc"]) ? given?["spellingLoc"] : given
    let key = "{at?["file"] ?? ""}:{at?["line"] ?? 0l}:{at?["col"] ?? 0l}|{kind}"
    name = d.text_sections?[key] ?? ""
    return key_exists(d.text_sections, key)
}

// a place clang's text dump prints in `line` from `at`, up to `stop` (", ", ">" or " "): `<invalid
// sloc>`, `col:C`, `line:L:C` or `file:L:C`, the omitted file and line the last place's
// (`place`, updated); the key `file:line:col` of the place, its file as `names` reads it, or "",
// and the offset past it
def private text_place(names : ClangNames; line : string; at : int; stop : string; var place : tuple<file : string; line : string>; var key : string&) : int {
    key = ""
    if (find(line, "<invalid sloc>", at) == at) {
        return at + 14
    }
    let from = find(line, "<", at) == at ? find(line, ">", at) + 1 : at
    var past = length(line)
    for (s in stop |> split("|")) {
        let p = find(line, s, from)
        past = p >= 0 && p < past ? p : past
    }
    let token = slice(line, at, past)
    let col_colon = rfind(token, ":")
    return past if (col_colon < 0)
    let col = slice(token, col_colon + 1)
    let head = slice(token, 0, col_colon)
    if (head != "col") {
        let line_colon = rfind(head, ":")
        return past if (line_colon < 0)
        place.line = slice(head, line_colon + 1)
        let file = slice(head, 0, line_colon)
        if (file != "line") {
            place.file = file
        }
    }
    key = "{clang_name(names, place.file)}:{place.line}:{col}"
    return past
}

// the implicit section names clang's text dump `out` gives into `d.text_sections`: each
// `PragmaClang<Kind>SectionAttr ... Implicit "<name>"` line keyed by its declaration, the nearest
// line above it at a lower depth naming a `...Decl`, by that declaration's place, the last
// place printed before it supplying an omitted file and line as clang omits them
[arch(at="ARCHITECTURE_DUMPER_SECTIONS.md#dumped-section-names")]
def private read_text_sections(var d : Dumper; out : string) {
    var place : tuple<file : string; line : string>
    var decls : array<tuple<depth : int; key : string>>
    peek_data(out) $(view) {
        var from = 0
        while (from < length(view)) {
            let stop = find(view, "\n", from)
            let line = slice(view, from, stop < 0 ? length(view) : stop)
            from = stop < 0 ? length(view) : stop + 1
            read_text_line(d, line, place, decls)
        }
    }
}

// one line of clang's text dump into `d.text_sections`, `place` and `decls` (`read_text_sections`)
def private read_text_line(var d : Dumper; line : string; var place : tuple<file : string; line : string>; var decls : array<tuple<depth : int; key : string>>) {
    var at = 0
    while (find(line, "|", at) == at || find(line, "`", at) == at || find(line, "-", at) == at || find(line, " ", at) == at) {
        at++
    }
    let depth = at
    let kind_end = find(line, " ", at)
    return if (kind_end <= at || find(line, "<", at) == at)
    let kind = slice(line, at, kind_end)
    at = kind_end + 1
    while (find(line, "0x", at) == at || find(line, "prev 0x", at) == at || find(line, "parent 0x", at) == at) {
        let blank = find(line, " ", find(line, "0x", at) == at ? at : find(line, " ", at) + 1)
        at = blank < 0 ? length(line) : blank + 1
    }
    while (!empty(decls) && decls[length(decls) - 1].depth >= depth) {
        decls |> pop()
    }
    var key : string
    if (find(line, "<", at) == at) {
        at = text_place(d.clang_names, line, at + 1, ", |>", place, key)
        if (find(line, ", ", at) == at) {
            at = text_place(d.clang_names, line, at + 2, ">", place, key)
        }
        at++
        if (ends_with(kind, "Decl") && find(line, " ", at) == at) {
            text_place(d.clang_names, line, at + 1, " ", place, key)
            decls |> push((depth = depth, key = key))
        }
    }
    let quoted = find(line, " Implicit \"")
    if (starts_with(kind, "PragmaClang") && ends_with(kind, "SectionAttr") && quoted >= 0 && !empty(decls)) {
        d.text_sections["{decls[length(decls) - 1].key}|{kind}"] = slice(line, quoted + 11, rfind(line, "\""))
    }
    // msvc's segment pragmas: `SectionAttr ... Implicit allocate "<name>"`
    let segment = find(line, " Implicit allocate \"")
    if (kind == "SectionAttr" && segment >= 0 && !empty(decls)) {
        d.text_sections["{decls[length(decls) - 1].key}|{kind}"] = slice(line, segment + 20, rfind(line, "\""))
    }
}

// the section name string literal text `raw` (between its quotes) spells: its value, or a startup
// table's name for a universal character name, which is not decoded
def private section_part(raw : string) : string {
    var value : string
    return literal_value(raw, value) ? value : ".init_array"
}

// the bytes string literal text `raw` (between its quotes) stands for into `value`: C99 6.4.4.4's
// simple, octal and hexadecimal escapes decoded; false for a universal character name
[arch(at="ARCHITECTURE_DUMPER.md#attributes-and-asm")]
def private literal_value(raw : string; var value : string&) : bool {
    var bytes : array<uint8>
    var ok = true
    peek_data(raw) $(view) {
        var at = 0
        while (at < length(view)) {
            var ch = int(view[at])
            at++
            if (ch == '\\' && at < length(view)) {
                let e = int(view[at])
                at++
                let simple = find("abfnrtv", to_char(e))
                if (simple >= 0) {
                    ch = int(SIMPLE_ESCAPES[simple])
                } elif (e >= '0' && e <= '7') {
                    ch = e - '0'
                    for (_ in range(2)) {
                        break if (at >= length(view) || int(view[at]) < '0' || int(view[at]) > '7')
                        ch = ch * 8 + int(view[at]) - '0'
                        at++
                    }
                } elif (e == 'x') {
                    ch = 0
                    while (at < length(view) && is_hex(int(view[at]))) {
                        let h = int(view[at])
                        ch = ch * 16 + (h <= '9' ? h - '0' : (h | 32) - 'a' + 10)
                        at++
                    }
                } elif (e == 'u' || e == 'U') {
                    ok = false
                } else {
                    ch = e
                }
            }
            bytes |> push(uint8(ch & 255))
        }
    }
    value = string(bytes)
    return ok
}

// the bytes `\a \b \f \n \r \t \v` stand for, in that order
let private SIMPLE_ESCAPES = fixed_array<uint8>(7u8, 8u8, 12u8, 10u8, 13u8, 9u8, 11u8)

// the section `name` a `#pragma clang section` sets for `keyword` (`data`, `text`, ...), its
// string literals joined, read where clang puts the implicit attribute `attr` it gives a
// declaration: the keyword of a `#pragma` line, or the `_Pragma` operator whose string spells
// one; false where the text there holds no `keyword =` followed by a literal
def private pragma_section_name(var d : Dumper; attr : JsonValue?; keyword : string; var name : string&) : bool {
    let at = loc_given(attr)
    let file = at?["file"] ?? ""
    let offset = int(at?["offset"] ?? -1l)
    return false if (empty(file) || offset < 0)
    if (!key_exists(d.source_texts, file)) {
        d.source_texts[file] = stat(file).is_reg ? fread(file) : ""
    }
    let text = d.source_texts?[file] ?? ""
    let stop = find(text, "\n", offset)
    var line = slice(text, offset, stop < 0 ? length(text) : stop)
    let expanded = d.pragma_by_use?["{file}:{offset}"] ?? ""
    if (!empty(expanded)) {
        line = expanded
    } elif (!starts_with(line, "_Pragma")) {
        line = pragma_line_expanded(d, file, offset, line)
    } else {
        let words <- pragma_words(line)
        return false if (length(words) < 3 || words[1] != "(" || !starts_with(words[2], "\""))
        line = destringized(words[2])
    }
    let words <- pragma_words(line)
    var found = false
    for (idx in range(length(words) - 1)) {
        continue if (words[idx] != keyword || words[idx + 1] != "=")
        var lit = idx + 2
        while (lit < length(words) && starts_with(words[lit], "\"")) {
            lit++
        }
        found = lit > idx + 2
        name = join([for (word in words[idx + 2..lit]); section_part(slice(word, 1))], "")
    }
    return found
}

// the text cursor `c`'s extent spans in its file, and the file's name; "" outside a file
def private extent_text(var d : Dumper; var c : CXCursor; var name : string&) : string {
    var file : CXFile
    var line, column, begin, end : uint
    var extent = clang_getCursorExtent(c)
    clang_getSpellingLocation(clang_getRangeStart(extent), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(begin))
    name = file_name(d.clang_names, file)
    clang_getSpellingLocation(clang_getRangeEnd(extent), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(end))
    return "" if (empty(name) || end < begin)
    if (!key_exists(d.source_texts, name)) {
        d.source_texts[name] = stat(name).is_reg ? fread(name) : ""
    }
    let text = d.source_texts?[name] ?? ""
    return int(end) <= length(text) ? slice(text, int(begin), int(end)) : ""
}

// a macro definition whose text spells `_Pragma`, kept by its name as the latest one: a macro
// another macro's body names is the one defined where that body expands
[arch(at="ARCHITECTURE_DUMPER.md#attributes-and-asm")]
def private register_pragma_definition(var d : Dumper; var c : CXCursor) {
    var file : string
    let text = extent_text(d, c, file)
    let name = string(clang_getCursorSpelling(c))
    if (find(text, PRAGMA_OPERATOR) >= 0) {
        d.pragma_defs[name] = text
    } elif (key_exists(d.pragma_defs, name)) {
        d.pragma_defs |> erase(name)
    }
    if (!empty(text)) {
        d.macro_bodies[name] = text
    } elif (key_exists(d.macro_bodies, name)) {
        d.macro_bodies |> erase(name)
    }
}

// a macro use `c` on a `#pragma` line, whose operands clang reads after expansion: the pragma text
// it expands to, by where its name stands, which is where clang puts a pragma's implicit attribute
// when the use spells the keyword (`pragma_section_name`)
[arch(at="ARCHITECTURE_DUMPER.md#attributes-and-asm")]
def private register_pragma_line_use(var d : Dumper; var c : CXCursor) {
    var use_file : string
    let use_text = extent_text(d, c, use_file)
    return if (empty(use_text))
    var file : CXFile
    var line, column, begin, end : uint
    var extent = clang_getCursorExtent(c)
    clang_getSpellingLocation(clang_getRangeStart(extent), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(begin))
    clang_getSpellingLocation(clang_getRangeEnd(extent), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(end))
    return if (!on_pragma_line(d.source_texts?[use_file] ?? "", int(begin)))
    var target = clang_getCursorReferenced(c)
    return if (clang_Cursor_isNull(target) != 0)
    var def_file : string
    let def_text = extent_text(d, target, def_file)
    var hidden : table<string>
    var words : array<string>
    return if (!expanded_words(d, def_text, use_text, hidden, 0, words))
    d.pragma_line_uses["{use_file}:{int(begin)}"] = PragmaLineUse(stop = int(end), text = join([for (w in words); starts_with(w, "\"") ? "{w}\"" : w], " "))
}

// whether offset `at` of `text` lies on a `#pragma` directive's line
def private on_pragma_line(text : string; at : int) : bool {
    return false if (at > length(text))
    var start = at
    peek_data(text) $(view) {
        while (start > 0 && int(view[start - 1]) != '\n') {
            start--
        }
    }
    let words <- pragma_words(slice(text, start, at))
    return length(words) >= 2 && words[0] == "#" && words[1] == "pragma"
}

// the words macro definition `def_text` (its name first) expands to at a use spelled `use_text`:
// a function-like macro's parameters replaced by the use's arguments (`replaced_words`), and the
// names of the macros `macro_bodies` holds expanded again (`rescanned_words`); false where a `#`
// precedes no parameter or the chain is deeper than `PRAGMA_MACRO_DEPTH`
def private expanded_words(d : Dumper; def_text, use_text : string; var hidden : table<string>; depth : int; var out : array<string>) : bool {
    return false if (depth > PRAGMA_MACRO_DEPTH)
    let words <- pragma_words(def_text)
    return false if (empty(words))
    let name = words[0]
    var body = 1
    var params : table<string; string>
    if (is_function_like(def_text, name)) {
        let args <- macro_arguments(use_text)
        var pidx = 0
        body = 2
        while (body < length(words) && words[body] != ")") {
            if (words[body] != ",") {
                params[words[body]] = pidx < length(args) ? args[pidx] : ""
                pidx++
            }
            body++
        }
        body++
    }
    var replaced : array<string>
    return false if (!replaced_words(words, body, params, replaced))
    hidden |> insert(name)
    return rescanned_words(d, replaced, hidden, depth, out)
}

// whether macro definition text `def_text`, its name `name` first, is a function-like one: a `(`
// right after the name
def private is_function_like(def_text, name : string) : bool => length(def_text) > length(name) && slice(def_text, length(name), length(name) + 1) == "("

// macro body `words` from index `body` into `replaced`, each parameter of `params` replaced by its
// argument's words, `#` stringizing one and `##` pasting two words; false for a `#` before no
// parameter
def private replaced_words(words : array<string>; body : int; params : table<string; string>; var replaced : array<string>) : bool {
    var paste = false
    var idx = body
    while (idx < length(words)) {
        let word = words[idx]
        let next = idx + 1 < length(words) ? words[idx + 1] : ""
        if (word == "#" && next == "#") {
            paste = true
            idx += 2
            continue
        }
        return false if (word == "#" && !key_exists(params, next))
        var inscope piece <- (word == "#" ? ["\"{replace(replace(params?[next] ?? "", "\\", "\\\\"), "\"", "\\\"")}"]
            : key_exists(params, word) ? pragma_words(params?[word] ?? "") : [word])
        idx += word == "#" ? 2 : 1
        var first = 0
        if (paste && !empty(replaced) && !empty(piece)) {
            replaced[length(replaced) - 1] = "{replaced[length(replaced) - 1]}{piece[0]}"
            first = 1
        }
        replaced |> push_from(piece[first..length(piece)])
        paste = false
    }
    return true
}

// words `replaced` into `out`, each name of a macro `macro_bodies` holds that `hidden` does not
// (one being expanded) expanded again, a function-like one only before a `(`, with its arguments
def private rescanned_words(d : Dumper; replaced : array<string>; hidden : table<string>; depth : int; var out : array<string>) : bool {
    var at = 0
    while (at < length(replaced)) {
        let word = replaced[at]
        let inner_def = d.macro_bodies?[word] ?? ""
        var stop = at + 1
        let inner_fn = !empty(inner_def) && is_function_like(inner_def, word)
        if (empty(inner_def) || key_exists(hidden, word) || (inner_fn && (stop >= length(replaced) || replaced[stop] != "("))) {
            out |> push(word)
            at++
            continue
        }
        if (inner_fn) {
            var nesting = 0
            while (stop < length(replaced)) {
                nesting += replaced[stop] == "(" ? 1 : replaced[stop] == ")" ? -1 : 0
                stop++
                break if (nesting == 0)
            }
        }
        let inner_use = join([for (w in replaced[at..stop]); starts_with(w, "\"") ? "{w}\"" : w], " ")
        var inscope inner : array<string>
        var inscope inner_hidden := hidden
        return false if (!expanded_words(d, inner_def, inner_use, inner_hidden, depth + 1, inner))
        out |> push_from(inner)
        at = stop
    }
    return true
}

// the text of pragma line `line`, which starts at `offset` of `file`, each macro use on it
// replaced by the text it expands to (`register_pragma_line_use`)
def private pragma_line_expanded(d : Dumper; file : string; offset : int; line : string) : string {
    var parts : array<string>
    peek_data(line) $(view) {
        var start = 0
        var at = 0
        while (at < length(view)) {
            let key = "{file}:{offset + at}"
            if (key_exists(d.pragma_line_uses, key)) {
                parts |> push(slice(view, start, at))
                var stop = at + 1
                get(d.pragma_line_uses, key) $(use) {
                    parts |> push(" {use.text} ")
                    stop = max(use.stop - offset, stop)
                }
                at = stop
                start = at
            } else {
                at++
            }
        }
        parts |> push(slice(view, min(start, length(view))))
    }
    return join(parts, "")
}

let PRAGMA_OPERATOR = "_Pragma"

// a macro expansion whose definition spells a `_Pragma`, itself or through the macros its body
// names: the pragma text it expands to, by where its name stands, which is where clang puts a
// pragma's implicit attribute (`pragma_section_name`)
[arch(at="ARCHITECTURE_DUMPER.md#attributes-and-asm")]
def private register_pragma_macro(var d : Dumper; var c : CXCursor) {
    return if (empty(d.pragma_defs))
    var target = clang_getCursorReferenced(c)
    return if (clang_Cursor_isNull(target) != 0)
    var def_file, use_file : string
    let def_text = extent_text(d, target, def_file)
    let use_text = extent_text(d, c, use_file)
    var file : CXFile
    var line, column, offset : uint
    clang_getSpellingLocation(clang_getCursorLocation(c), safe_addr(file), safe_addr(line), safe_addr(column), safe_addr(offset))
    var text = ""
    if (expand_pragmas(d, def_text, use_text, clang_Cursor_isMacroFunctionLike(target) != 0u, 0, text)) {
        d.pragma_by_use["{file_name(d.clang_names, file)}:{int(offset)}"] = text
    }
}

// the deepest chain of macros a pragma text is followed through
let PRAGMA_MACRO_DEPTH = 16

// the pragma texts, one per line, macro definition `def_text` (its name first) expands to at a use
// spelled `use_text`: each `_Pragma` operand destringized, a `#` parameter of a function-like
// macro stringized from the use's argument, and each name of a macro `pragma_defs` holds followed;
// false where the body spells a `_Pragma` some other way or holds none
def private expand_pragmas(d : Dumper; def_text, use_text : string; fn_like : bool; depth : int; var text : string&) : bool {
    return false if (depth > PRAGMA_MACRO_DEPTH)
    let words <- pragma_words(def_text)
    var body = 1
    var params : table<string; string>
    if (fn_like) {
        let args <- macro_arguments(use_text)
        var pidx = 0
        body = 2
        while (body < length(words) && words[body] != ")") {
            if (words[body] != ",") {
                params[words[body]] = pidx < length(args) ? args[pidx] : ""
                pidx++
            }
            body++
        }
        body++
    }
    var found = false
    var at = body
    while (at < length(words)) {
        let word = words[at]
        if (word == PRAGMA_OPERATOR) {
            return false if (at + 3 >= length(words) || words[at + 1] != "(")
            var operand = ""
            if (words[at + 2] == "#" && key_exists(params, words[at + 3]) && at + 4 < length(words) && words[at + 4] == ")") {
                operand = params?[words[at + 3]] ?? ""
                at += 5
            } elif (starts_with(words[at + 2], "\"") && words[at + 3] == ")") {
                operand = destringized(words[at + 2])
                at += 4
            } else {
                return false
            }
            text = empty(text) ? operand : "{text}\n{operand}"
            found = true
        } elif (key_exists(d.pragma_defs, word) && !key_exists(params, word)) {
            var inner = ""
            return false if (!expand_pragmas(d, d.pragma_defs?[word] ?? "", "", false, depth + 1, inner))
            text = empty(text) ? inner : "{text}\n{inner}"
            found = true
            at++
        } else {
            at++
        }
    }
    return found
}

// the arguments of a function-like macro's use `use_text` (its name first), each the text between
// its commas at the outer parentheses, blanks around it dropped and runs of blanks one space, as `#`
// stringizes it but for the quoting: the pragma reads the argument's words
def private macro_arguments(use_text : string) : array<string> {
    var args : array<string>
    let open = find(use_text, "(")
    return <- args if (open < 0)
    var depth = 0
    var start = open + 1
    var quoted = false
    peek_data(use_text) $(view) {
        for (at in range(open + 1, length(view))) {
            let ch = int(view[at])
            if (quoted) {
                quoted = ch != '"' || int(view[at - 1]) == '\\'
            } elif (ch == '"') {
                quoted = true
            } elif (ch == '(') {
                depth++
            } elif ((ch == ',' || ch == ')') && depth == 0) {
                args |> push(join([for (w in split(slice(use_text, start, at), " ")); w; where !empty(w)], " "))
                start = at + 1
                break if (ch == ')')
            } elif (ch == ')') {
                depth--
            }
        }
    }
    return <- args
}

// the text a `_Pragma` operand spells, string literal `word` as `pragma_words` gives it: its
// `\"` and `\\` escapes undone
def private destringized(word : string) : string => replace(replace(slice(word, 1), "\\\"", "\""), "\\\\", "\\")

// the tokens of a pragma's text: a word, a punctuator, a string literal as `"` and its spelling
// between the quotes; an unterminated literal ends the list
def private pragma_words(text : string) : array<string> {
    var words : array<string>
    peek_data(text) $(view) {
        var at = 0
        let size = length(view)
        while (at < size) {
            let ch = int(view[at])
            var stop = at + 1
            if (ch == '"') {
                while (stop < size && int(view[stop]) != '"') {
                    stop += int(view[stop]) == '\\' ? 2 : 1
                }
                break if (stop >= size)
                words |> push("\"{slice(view, at + 1, stop)}")
                stop++
            } elif (is_alnum(ch) || ch == '_') {
                while (stop < size && (is_alnum(int(view[stop])) || int(view[stop]) == '_')) {
                    stop++
                }
                words |> push(slice(view, at, stop))
            } elif (!is_white_space(ch)) {
                words |> push(slice(view, at, stop))
            }
            at = stop
        }
    }
    return <- words
}

// the names every parameter and variable declared under `js` takes
def private local_names(js : JsonValue?) : table<string> {
    var names : table<string>
    collect_local_names(js, names)
    return <- names
}

def private collect_local_names(js : JsonValue?; var names : table<string>) {
    for (idx in range(child_count(js))) {
        let kid = (js?["inner"] as _array)[idx]
        let kind = node_kind(kid)
        if (kind == "VarDecl" || kind == "ParmVarDecl") {
            names |> insert(kid?["name"] ?? "")
        }
        collect_local_names(kid, names)
    }
}

// the names the block-scope `extern` declarations and function prototypes under `js` declare
def private collect_block_externs(js : JsonValue?; var names : table<string>) {
    for (idx in range(child_count(js))) {
        let kid = (js?["inner"] as _array)[idx]
        let kind = node_kind(kid)
        if (kind == "FunctionDecl" || (kind == "VarDecl" && (kid?["storageClass"] ?? "") == "extern")) {
            names |> insert(kid?["name"] ?? "")
        }
        collect_block_externs(kid, names)
    }
}

// whether declaration `js` writes a `section` attribute itself
def private has_written_section(js : JsonValue?) : bool {
    for (idx in range(child_count(js))) {
        let attr = (js?["inner"] as _array)[idx]
        return true if (node_kind(attr) == "SectionAttr" && !(attr?["inherited"] ?? false) && !(attr?["implicit"] ?? false))
    }
    return false
}

// the names the program's top-level declarations define: a function with a body, a variable
// that is not `extern` or carries an initializer
def private collect_defined_names(var d : Dumper; js : JsonValue?) {
    // a block-scope `extern` names a unit-level entity a hoisted static must not take; the walk
    // covers the whole AST, so it meets the top-level declarations the loop below adds again
    collect_block_externs(js, d.file_scope_names)
    var emitted : table<string>
    for (idx in range(child_count(js))) {
        let decl = (js?["inner"] as _array)[idx]
        let kind = node_kind(decl)
        if (kind == "FunctionDecl" || kind == "VarDecl") {
            let name = decl?["name"] ?? ""
            d.file_scope_names |> insert(name)
            if ((decl?["storageClass"] ?? "") == "static" && !key_exists(emitted, name)) {
                d.unemitted_names |> insert(name)
            }
            if (decl?["isUsed"] ?? false) {
                emitted |> insert(name)
                d.unemitted_names |> erase(name)
            }
            if (has_written_section(decl)) {
                d.section_decl_of[name] = node_key(d, decl)
            }
        }
        let extern_var = kind == "VarDecl" && (decl?["storageClass"] ?? "") == "extern" && !is_present(decl?["init"])
        let body = kind == "FunctionDecl" && has_child_kind(decl, "CompoundStmt")
        if (body || (kind == "VarDecl" && !extern_var)) {
            d.defined_names |> insert(decl?["name"] ?? "")
        }
    }
}

def private has_child_kind(js : JsonValue?; kind : string) : bool {
    for (idx in range(child_count(js))) {
        if (node_kind((js?["inner"] as _array)[idx]) == kind) {
            return true
        }
    }
    return false
}

let MARKER_KINDS <- {"CaseStmt", "DefaultStmt", "LabelStmt"}

// `case v:`, `default:` and `name:` are markers in the statement list, each followed by the
// statement clang nests under it; clang nests shared labels (`case 2: case 3: s`) one under
// the other
// whether a case label's constant is a character literal under clang's wrappers
def private is_char_literal(js : JsonValue?) : bool {
    let kind = node_kind(js)
    if (kind == "ConstantExpr" || kind == "ParenExpr" || kind == "ImplicitCastExpr") {
        return child_count(js) > 0 && is_char_literal((js?["inner"] as _array)[0])
    }
    return kind == "CharacterLiteral"
}

// the width in bits of a value of type `t` an `int_lit` writes: an integer type's own, an enum's the
// target's `int`, 64 for any other
def private bits_of_value(d : Dumper; t : int) : int {
    let ty & = unsafe(d.tu.types[t])
    return ty.k == "int" ? ty.w : ty.k == "enum" ? d.tu.target.int_w : 64
}

// value `v` as integer type `t` holds it: wrapped to its width, sign-extended when it is signed
// (a 64-bit type keeps the bits)
def private held_in(t : CirType; v : int64) : int64 {
    if (t.k != "int" || t.w >= 64) {
        return v
    }
    let low = v & ((1l << int64(t.w)) - 1l)
    return t.is_signed && (low >> int64(t.w - 1)) != 0l ? low - (1l << int64(t.w)) : low
}

// clang's value `v` of a plain case label as the controlling type `cond` holds it, but under an
// unsigned `cond` for a label whose source `value` is signed: the source's own value where `cond`'s
// width holds `v` as that signed value, so `case -1:` and `case -2L:` under `unsigned` are -1 and
// -2 (the emitter's `-1u`, `-2u`), as the source spells them and clang's AST shows them; any other
// source (`case -5000000000LL:` there) is the value `cond` holds
def private label_value(cond : CirType; v : int64; value : CaseValue) : int64 {
    let held = held_in(cond, v)
    if (cond.k != "int" || cond.is_signed || !value.source_signed) {
        return held
    }
    return held_in(CirType(k = "int", w = cond.w, is_signed = true), held) == value.source ? value.source : held
}

def private dump_case(var d : Dumper; js : JsonValue?; var into : array<CirStmt?>) : bool {
    let at = loc_of(d, js)
    let kind = node_kind(js)
    let kids = js?["inner"]
    let nkids = child_count(js)
    if (kind == "LabelStmt") {
        into |> push(new CirStmt(s = "label", label_name = js?["name"] ?? "", loc = at))
    } elif (kind == "CaseStmt") {
        // a GNU range's children are its two ends, then the statement
        let is_range = js?["isGNURange"] ?? false
        // a site where libclang walks a label the dump does not write has no ordinal to trust
        let at_label = d.case_ordinals?[js?["id"] ?? ""] ?? (site = "", ordinal = -1)
        let value_key = "{at_label.site}#{at_label.ordinal}"
        let ends = d.case_values?[value_key] ?? CaseValue()
        if (!key_exists(d.case_values, value_key) || (d.case_counts?[at_label.site] ?? 0) != (d.case_dump_counts?[at_label.site] ?? 0)) {
            fail(d, "a case label libclang gives no value of is not lowered", at)
            return false
        }
        // clang converts each end to the controlling type, which is the first end's own type here
        let cond_t = node_type(d, (kids as _array)[0], at)
        if (cond_t < 0) {
            return false
        }
        let v = is_range ? held_in(d.tu.types[cond_t], ends.lo) : label_value(d.tu.types[cond_t], ends.lo, ends)
        let hi = is_range ? held_in(d.tu.types[cond_t], ends.hi) : 0l
        let unsigned64 = d.tu.types[cond_t].k == "int" && !d.tu.types[cond_t].is_signed && d.tu.types[cond_t].w >= 64
        let empty_range = is_range && (unsigned64 ? uint64(v) > uint64(hi) : v > hi)
        // an empty range labels nothing: its statement stays, reached by falling into it
        if (!empty_range) {
            let is_char = is_char_literal((kids as _array)[0]) && (!is_range || is_char_literal((kids as _array)[1]))
            into |> push(new CirStmt(s = "case", v = v, is_char = is_char, is_range = is_range, hi = hi, loc = at))
        }
    } else {
        into |> push(new CirStmt(s = "default", loc = at))
    }
    let sub = (kids as _array)[nkids - 1]
    let sub_kind = node_kind(sub)
    if (key_exists(MARKER_KINDS, sub_kind)) {
        return dump_case(d, sub, into)
    }
    if (sub_kind == "DeclStmt") {
        return dump_decl_stmt(d, sub, into)
    }
    var st = dump_stmt(d, sub)
    if (st == null) {
        return false
    }
    into |> push(st)
    return true
}

def private dump_switch(var d : Dumper; js : JsonValue?; at : CirLoc) : CirStmt? {
    let kids = js?["inner"]
    var ok = true
    var st = new CirStmt(s = "switch", loc = at)
    st.cond = child_count(js) > 1 ? slot_expr(d, kids, 0, ok) : null
    st.body_s = child_count(js) > 1 ? slot_stmt(d, kids, 1, ok) : null
    if (!ok || st.cond == null || st.body_s == null) {
        fail(d, "switch without a condition or a body", at)
        delete_stmt(st)
        return null
    }
    return st
}

def dump_stmt(var d : Dumper; js : JsonValue?) : CirStmt? {
    if (empty(d.static_var)) {
        // a held direct read lives in its own statement's expressions (`read_fold`)
        d.static_values |> clear()
    }
    var st = dump_stmt_node(d, js)
    // an expression statement's marks are its expression's (`dump_expr`)
    if (st != null && st.s != "expr") {
        get(d.fn_macros.fn_marks, unsafe(reinterpret<uint64>(js))) $(uses) {
            for (u in uses) {
                st.fn_macro |> push_clone(u)
            }
        }
    }
    return st
}

def private dump_stmt_node(var d : Dumper; js : JsonValue?) : CirStmt? {
    let at = loc_of(d, js)
    let kind = node_kind(js)
    if (kind == "CompoundStmt") {
        return dump_compound(d, js, at)
    }
    if (kind == "ReturnStmt") {
        var st = new CirStmt(s = "return", loc = at)
        if (child_count(js) > 0) {
            st.e = child_expr(d, js?["inner"], 0)
            if (st.e == null) {
                delete_stmt(st)
                return null
            }
        }
        return st
    }
    let leaf = LEAF_STMTS?[kind] ?? ""
    if (!empty(leaf)) {
        return new CirStmt(s = leaf, loc = at)
    }
    if (key_exists(GNU_STMT_KINDS, kind)) {
        return dump_gnu_stmt(d, js, kind, at)
    }
    if (key_exists(SCOPE_STMTS, kind)) {
        // a selection or iteration statement is a block (C99 6.8.4p3, 6.8.5p5): a tag its
        // operands or a `for`'s declarations define ends with it
        d.tag_scopes |> emplace(table<string; int>())
        open_unwalked_tags(d, js)
        var st = kind == "SwitchStmt" ? dump_switch(d, js, at) : kind == "ForStmt" ? dump_for(d, js, at) : dump_loop_or_if(d, js, kind, at)
        d.tag_scopes |> pop()
        return st
    }
    if (kind == "GotoStmt") {
        let target = d.label_names?[js?["targetLabelDeclId"] ?? ""] ?? ""
        if (empty(target)) {
            fail(d, "goto to a label the function does not declare", at)
            return null
        }
        return new CirStmt(s = "goto", label_name = target, loc = at)
    }
    if (kind == "IndirectGotoStmt") {
        fail(d, "a computed goto through a label address is outside the dialect", at)
        return null
    }
    if (key_exists(MARKER_KINDS, kind)) {
        // a marker directly as a body, `switch (x) case 1: s;` or `if (c) name: s;`
        var wrapped = new CirStmt(s = "compound", loc = at)
        if (!dump_case(d, js, wrapped.body)) {
            delete_stmt(wrapped)
            return null
        }
        return wrapped
    }
    if (key_exists(EXPR_KINDS, kind) || kind == "StmtExpr") {
        // a bare statement expression `({ ... });` is no expression kind: `dump_expr_stmt` takes it
        return dump_expr_stmt(d, js, at)
    }
    fail(d, "unsupported statement `{kind}`", at)
    return null
}

// an expression statement: a statement block (`is_statement_block`) as its block, any other
// expression as the `expr` statement
def private dump_expr_stmt(var d : Dumper; js : JsonValue?; at : CirLoc) : CirStmt? {
    if (is_statement_block(js)) {
        return dump_statement_block(d, js, at)
    }
    var e = dump_expr(d, js)
    if (e == null) {
        return null
    }
    return new CirStmt(s = "expr", e = e, loc = at)
}

// whether `js` is a GNU statement expression `({ ... })` that an expression statement evaluates for
// its effect alone, through parentheses, `__extension__` and a cast to `void`
def private is_statement_block(js : JsonValue?) : bool {
    let kind = node_kind(js)
    if (child_count(js) != 1) {
        return false
    }
    if (kind == "StmtExpr") {
        return node_kind((js?["inner"] as _array)[0]) == "CompoundStmt"
    }
    let unwraps = kind == "ParenExpr" || (kind == "UnaryOperator" && (js?["opcode"] ?? "") == "__extension__") || (kind == "CStyleCastExpr" && (js?["castKind"] ?? "") == "ToVoid")
    return unwraps && is_statement_block((js?["inner"] as _array)[0])
}

// the block of a statement expression `is_statement_block` accepts, as a compound statement
def private dump_statement_block(var d : Dumper; js : JsonValue?; at : CirLoc) : CirStmt? {
    let inner = (js?["inner"] as _array)[0]
    return node_kind(js) == "StmtExpr" ? dump_compound(d, inner, at) : dump_statement_block(d, inner, at)
}

// a record's definition: nested records first, since a field's type precedes the field; a
// forward declaration adds nothing; the slot comes from the libclang layout at this location
def private dump_record_decl(var d : Dumper; js : JsonValue?) : bool {
    let at = loc_of(d, js)
    // a forward declaration adds nothing, and neither does glibc's tag, which a file that includes
    // no header defines itself: every spelling of it is the opaque `jmp_buf` record
    // (`jmp_buf_type`), so its fields name nothing
    let complete = js?["completeDefinition"] ?? false
    if (!complete && !empty(d.tag_scopes) && !is_present(js?["previousDecl"])) {
        // `struct T;` in a block, or a first `struct T *p`, declares a new incomplete type there,
        // which a definition elsewhere would be read as: refused for `struct T;` alone, and for
        // a tag defined more than once; a first `struct W *p` of a tag defined once is that
        // definition, as it always was
        let spelling = "{js?["tagUsed"] ?? "struct"} {js?["name"] ?? ""}"
        if (key_exists(d.shared_tags, spelling) || (d.lone_tag_decl && key_exists(d.record_by_spelling, spelling))) {
            fail(d, "`{spelling}` declared in a block hides its definitions elsewhere in this file with a new incomplete type; not lowered yet", at)
            return false
        }
    }
    if (!complete || (js?["name"] ?? "") == "__jmp_buf_tag") {
        return true
    }
    for (idx in range(child_count(js))) {
        let kid = (js?["inner"] as _array)[idx]
        if ((node_kind(kid) == "RecordDecl" || node_kind(kid) == "EnumDecl") && !dump_type_decl(d, kid)) {
            return false
        }
    }
    return anchor_type(d, js, at, false)
}

// the record member expression `js` names by its field's declaration, -1 for another node
def private member_of(d : Dumper; js : JsonValue?) : int => node_kind(js) == "MemberExpr" ? (d.member_records?[js?["referencedMemberDecl"] ?? ""] ?? -1) : -1

// the record each field of record definition `js` (record `idx`) names, by the field's id:
// the dump's `FieldDecl`s, an anonymous member's implicit one included, are libclang's fields in
// order; where the counts differ no field is noted
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#shared-tags")]
def private note_member_records(var d : Dumper; js : JsonValue?; idx : int) {
    var ids : array<string>
    let kids = js?["inner"]
    if (kids is _array) {
        for (kid in kids as _array) {
            if (node_kind(kid) == "FieldDecl") {
                ids |> push(kid?["id"] ?? "")
            }
        }
    }
    if (length(ids) == length(d.records[idx].fields)) {
        for (id, f in ids, d.records[idx].fields) {
            d.member_records[id] = f.record
        }
    }
}

// the anchor of a record or enum definition: the type from the libclang entry at the node's
// location, pushed as its `record` or `enumdef` declaration
def private anchor_type(var d : Dumper; js : JsonValue?; at : CirLoc; is_enum : bool) : bool {
    let key = is_enum ? node_instance_key(d, d.enum_instances, "enum definition", js, at) : node_instance_key(d, d.record_instances, "record definition", js, at)
    let idx = is_enum ? (d.enum_by_loc?[key] ?? -1) : (d.record_by_loc?[key] ?? -1)
    if (idx < 0) {
        fail(d, "libclang reports no {is_enum ? "enum" : "record"} definition at this location", at)
        return false
    }
    if (!is_enum) {
        note_member_records(d, js, idx)
    }
    let tag = is_enum ? d.enums[idx].c_spelling : d.records[idx].c_spelling
    if (!empty(d.tag_scopes) && key_exists(d.shared_tags, tag)) {
        // the block's definition hides an outer one of its tag from here to the block's end
        d.tag_scopes[length(d.tag_scopes) - 1][tag] = idx
    } elif (key_exists(d.shared_tags, tag) && is_unnamed_tag(tag_of(tag))) {
        // an unnamed file-scope definition clang spells as another one names the declarations
        // that follow it, up to the next
        d.file_record_by_tag[tag] = idx
    }
    let t = is_enum ? enum_type(d, d.enums[idx].spelling, at) : record_type(d, d.records[idx].spelling, at)
    if (t < 0) {
        return false
    }
    if (key_exists(is_enum ? d.enums_at_use : d.anchored_at_use, idx)) {
        // a statement expression's record or enum is anchored where it was first interned
        return true
    }
    d.tu.decls |> push(new CirDecl(k = is_enum ? "enumdef" : "record", name = d.tu.types[t].name, c_name = d.tu.types[t].name, t = t, loc = at))
    return true
}

// a typedef is transparent (every node type is desugared) but keeps its slot for readable
// emission and names the type `offsetof` spells
def private dump_typedef_decl(var d : Dumper; js : JsonValue?) : bool {
    let at = loc_of(d, js)
    let to = node_type(d, js, at)
    if (to < 0) {
        return false
    }
    let name = js?["name"] ?? ""
    // a node's type naming this declaration is its canonical spelling where the desugared one
    // names a shared typedef name (`type_spelling`); a shared name is this declaration's in a
    // block, from here to the block's end
    let spelled = d.typedef_by_loc?[node_instance_key(d, d.typedef_instances, "typedef", js, at)] ?? ""
    if (!empty(spelled)) {
        d.typedef_by_id[js?["id"] ?? ""] = spelled
    }
    if (key_exists(d.shared_typedefs, name) && !empty(d.tag_scopes)) {
        // every block's typedef the dump meets is in a program function, whose body the libclang
        // walk registers whole (`register_typedef`), at the key of the same name location
        d.tag_scopes[length(d.tag_scopes) - 1]["typedef {name}"] = length(d.block_typedefs)
        d.block_typedefs |> push(spelled)
    }
    var t = CirType(k = "typedef", name = name, to = to)
    let idx = intern(d, "typedef:{name}", t)
    d.tu.decls |> push(new CirDecl(k = "typedefdecl", name = name, c_name = name, t = idx, loc = at))
    return true
}

// an enum's definition: the type from the libclang entry at this location, and its anchor; a
// forward declaration (`enum E;`, no enumerators) adds nothing
def private dump_enum_decl(var d : Dumper; js : JsonValue?) : bool {
    let at = loc_of(d, js)
    if (child_count(js) == 0) {
        return true
    }
    return anchor_type(d, js, at, true)
}

def private dump_type_decl(var d : Dumper; js : JsonValue?) : bool {
    let kind = node_kind(js)
    return kind == "RecordDecl" ? dump_record_decl(d, js) : kind == "EnumDecl" ? dump_enum_decl(d, js) : dump_typedef_decl(d, js)
}

// the child index of a variable's initializer, the last child that is no attribute (`visibility`
// adds one) and no doc comment (`FullComment`); -1 when it has none. The variable of C-IR type `t`
// fails closed into `ok` where das places it, an `automatic` or a static object, short of the larger
// of its own `aligned` and an `aligned` typedef's (`object_alignment_refusal`), and at an alignment
// it asks for that the dump does not give: `_Alignas`, an `aligned` typedef's without a value. A
// parameter (`at_attribute`) is refused at its own largest attribute where that one alone does so
[arch(at="ARCHITECTURE_OBJECT_ALIGNMENT.md#object-alignment")]
def private initializer_of(var d : Dumper; js : JsonValue?; at : CirLoc; t : int; automatic : bool; var ok : bool&; at_attribute : bool = false) : int {
    var init = -1
    var own = 0
    var own_at = at
    let name = js?["name"] ?? ""
    for (idx in range(child_count(js))) {
        let kid = (js?["inner"] as _array)[idx]
        let kind = node_kind(kid)
        if (kind == "AlignedAttr") {
            let value = gnu_aligned_value(d, kid)
            if (value < 0 && ok) {
                fail(d, "`{name}`: an alignment on a variable (`_Alignas`, `aligned`) is not lowered yet", at)
                ok = false
            }
            if (value > own) {
                own = value
                own_at = at_attribute ? loc_of(d, kid) : at
            }
        } elif (!(kind |> ends_with("Attr")) && kind != "FullComment") {
            init = idx
        }
    }
    let place = at_attribute && !empty(object_alignment_refusal(name, own, type_align(d.tu, t), automatic)) ? own_at : at
    // an unnamed parameter is no object anything addresses
    ok = ok && ((at_attribute && empty(name)) || object_aligned(d, name, js?["type"], own, t, automatic, place))
    return init
}

// false with the error set at `at` where `object_alignment_error` gives one
def private object_aligned(var d : Dumper; name : string; spelled : JsonValue?; own, t : int; automatic : bool; at : CirLoc) : bool {
    let error = object_alignment_error(d, name, spelled, own, t, automatic)
    if (!empty(error)) {
        fail(d, error, at)
    }
    return empty(error)
}

// the error where das places object `name` (a compound literal's "") of C-IR type `t` and dump type
// `spelled`, an `automatic` or a static one, short of the larger of its own `aligned` value `own`
// and an `aligned` typedef's, or where that typedef's has no value; "" for none
[arch(at="ARCHITECTURE_OBJECT_ALIGNMENT.md#object-alignment")]
def private object_alignment_error(d : Dumper; name : string; spelled : JsonValue?; own, t : int; automatic : bool) : string {
    let typedef_align = object_typedef_alignment(d, spelled)
    if (typedef_align == 0) {
        let object = empty(name) ? "a compound literal" : "`{name}`"
        return "{object}: an `aligned` typedef whose alignment the dump does not give is not lowered yet"
    }
    let what = object_alignment_refusal(name, max(own, typedef_align), type_align(d.tu, t), automatic)
    return empty(what) ? "" : "{what} is not lowered yet"
}

// the value of `AlignedAttr` node `js` written as GNU `aligned` or `__aligned__`, 16 (the target's
// largest) without an argument; -1 for another spelling (`_Alignas`, `alignas`) or no value
def private gnu_aligned_value(var d : Dumper; js : JsonValue?) : int {
    let begin = js?["range"]?["begin"]
    let at = is_present(begin?["spellingLoc"]) ? begin?["spellingLoc"] : begin
    let file = at?["file"] ?? ""
    let offset = int(at?["offset"] ?? -1l)
    return -1 if (empty(file) || offset < 0)
    if (!key_exists(d.source_texts, file)) {
        d.source_texts[file] = stat(file).is_reg ? fread(file) : ""
    }
    let text = d.source_texts?[file] ?? ""
    var word = offset
    peek_data(text) $(bytes) {
        while (word < length(bytes) && is_word_byte(int(bytes[word]))) {
            word++
        }
    }
    let spelling = slice(text, offset, word)
    return -1 if (spelling != "aligned" && spelling != "__aligned__")
    if (child_count(js) == 0 || !is_present((js?["inner"] as _array)[0]?["kind"])) {
        return 16
    }
    let value = (js?["inner"] as _array)[0]?["value"] ?? ""
    return empty(value) ? -1 : to_int(value)
}

// clang's alignment an `aligned` typedef gives the object of JSON type `spelled`, its own or as an
// array's element: the attribute's value; -1 for none, 0 where the dump gives no value
def private object_typedef_alignment(d : Dumper; spelled : JsonValue?) : int {
    let id = spelled?["typeAliasDeclId"] ?? ""
    if (key_exists(d.aligned_ids, id)) {
        return d.aligned_ids?[id] ?? 0
    }
    var align = -1
    for (word in aligning_words(spelled?["qualType"] ?? "")) {
        if (key_exists(d.aligned_names, word)) {
            let value = d.aligned_names?[word] ?? 0
            align = align == 0 || value == 0 ? 0 : max(align, value)
        }
    }
    return align
}

// a function's parameters and body into `fn`; the parameters of a definition (`defines`) are
// locals of the function being dumped
def private dump_fn_children(var d : Dumper; js : JsonValue?; var fn : CirDecl?; defines : bool) : bool {
    let kids = js?["inner"]
    var entry : array<CirExpr?>
    var names : table<string; string>
    if (defines && !empty(d.entry_helpers) && !entry_expressions(d, js, entry, names)) {
        return false
    }
    for (idx in range(child_count(js))) {
        let child = (kids as _array)[idx]
        let ck = node_kind(child)
        if (ck == "ParmVarDecl") {
            let pat = loc_of(d, child)
            let pt = node_type(d, child, pat)
            if (pt < 0) {
                return false
            }
            var placed = true
            if (defines) {
                // a definition's parameter is an automatic object
                initializer_of(d, child, pat, pt, true, placed, true)
            }
            if (!placed) {
                return false
            }
            let pname = !defines ? child?["name"] ?? "" : key_exists(names, child?["id"] ?? "") ? names?[child?["id"] ?? ""] ?? "" : local_name(d, child?["name"] ?? "")
            fn.params |> push(CirParam(name = pname, t = pt))
            d.decl_names[child?["id"] ?? ""] = pname
        } elif (ck == "CompoundStmt") {
            d.label_names |> clear()
            collect_labels(d, child)
            d.case_fn = js?["name"] ?? ""
            d.case_ordinals |> clear()
            d.case_dump_counts |> clear()
            number_cases(d, child)
            // a `used` attribute on any declaration before the definition is the definition's, inherited
            if (!join_condition_folds(d, child, js?["name"] ?? "", has_child_kind(js, "UsedAttr"))) {
                return false
            }
            fn.body = dump_stmt(d, child)
            d.condition_folds |> clear()
            if (fn.body == null) {
                return false
            }
            open_with_entry(fn.body, entry)
        } elif (ck |> ends_with("Attr") || ck == "FullComment") {
            continue // attributes: `check_attributes`; a doc comment changes nothing
        } else {
            fail(d, "unsupported child `{ck}` of function `{fn.c_name}`", loc_of(d, child))
            return false
        }
    }
    return true
}

// the entry expressions of definition `js`'s parameter sizes into `entry` (one per parameter, null
// for none or a size with no effect) and each parameter's local name into `names` by its id. The
// parameters go in declaration order (a K&R declaration list's), each size typed by its helper
// whose parameters stand, by name, for the parameters declared before it (a K&R helper lists them in
// the identifier list's order, which the declaration list may change); a parameter takes a free name when
// a size typed so far reads a file-scope name it spells, which it would shadow in the body
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private entry_expressions(var d : Dumper; js : JsonValue?; var entry : array<CirExpr?>; var names : table<string; string>) : bool {
    let params <- [for (idx in range(child_count(js))); idx; where node_kind((js?["inner"] as _array)[idx]) == "ParmVarDecl"]
    entry |> resize(length(params))
    var order <- [for (i in range(length(params))); i]
    sort(order) <| cmp_by(param_offset(js, params[_]))
    var done : array<int>
    done |> reserve(length(order))
    for (i in order) {
        let param = (js?["inner"] as _array)[params[i]]
        let file = d.entry_files?[param?["loc"]?["file"] ?? ""] ?? -1
        let helper = d.entry_helpers?[entry_helper_name(file, param_offset(js, params[i]))] ?? null
        if (helper != null) {
            var size = -1
            for (idx in range(child_count(helper))) {
                let hk = (helper?["inner"] as _array)[idx]
                if (node_kind(hk) == "ParmVarDecl") {
                    let spelled = hk?["name"] ?? ""
                    for (j in done) {
                        let earlier = (js?["inner"] as _array)[params[j]]
                        if (!empty(spelled) && (earlier?["name"] ?? "") == spelled) {
                            d.decl_names[hk?["id"] ?? ""] = names?[earlier?["id"] ?? ""] ?? ""
                        }
                    }
                } elif (node_kind(hk) == "CompoundStmt" && child_count(hk) > 0) {
                    size = idx
                }
            }
            let size_js = size < 0 ? null : ((helper?["inner"] as _array)[size]?["inner"] as _array)[0]
            var e = size_js == null ? null : dump_expr(d, size_js)
            if (e == null) {
                return false
            }
            if (entry_has_effect(d, e)) {
                if (holds_kind(size_js, "PredefinedExpr")) {
                    delete_expr(e)
                    // queue row 129: the sizes are not read from the cursor tree
                    fail(d, "a parameter size that may have an effect and spells `__func__`, `__FUNCTION__` or `__PRETTY_FUNCTION__` is not lowered: its entry statement would read the name of its helper, where clang gives the name outside any function", loc_of(d, size_js))
                    return false
                }
                entry[i] = e
            } else {
                delete_expr(e)
            }
        }
        done |> push(i)
        var local = local_name(d, param?["name"] ?? "")
        for (j in done) {
            if (!empty(local) && refers_to(entry[j], local)) {
                local = free_fn_name(d, local)
                d.fn_all_locals |> insert(local)
            }
        }
        names[param?["id"] ?? ""] = local
    }
    return true
}

// whether node `js` or a node under it is of kind `kind`
def private holds_kind(js : JsonValue?; kind : string) : bool {
    if (node_kind(js) == kind) {
        return true
    }
    for (idx in range(child_count(js))) {
        if (holds_kind((js?["inner"] as _array)[idx], kind)) {
            return true
        }
    }
    return false
}

// the file offset of the name of parameter `idx` of function node `js`
def private param_offset(js : JsonValue?; idx : int) : int =>
    int((js?["inner"] as _array)[idx]?["loc"]?["offset"] ?? -1l)

// whether size expression `x` has an effect: anything but a literal, a reference to a non-volatile
// object or an enumerator, a unary operator other than ++ and --, a binary one other than an
// assignment, ?:, a cast and a folded sizeof or _Alignof, over operands of the same
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private entry_has_effect(d : Dumper; x : CirExpr?) : bool {
    if (x == null) {
        return false
    } elif (x.e == "int_lit" || x.e == "float_lit" || x.e == "enum_ref" || x.e == "sizeof_v" || x.e == "alignof_v") {
        return false
    } elif (x.e == "ref") {
        return x.vol || d.tu.types[x.t].k == "func"
    } elif (x.e == "un") {
        return x.vol || x.op == "preinc" || x.op == "predec" || x.op == "postinc" || x.op == "postdec" || entry_has_effect(d, x.a)
    } elif (x.e == "bin" || x.e == "comma") {
        return entry_has_effect(d, x.a) || entry_has_effect(d, x.b)
    } elif (x.e == "cond") {
        return entry_has_effect(d, x.c) || entry_has_effect(d, x.a) || entry_has_effect(d, x.b)
    } elif (x.e == "cast") {
        return entry_has_effect(d, x.a)
    }
    return true
}

// whether expression `x` holds a reference spelling `name`
def private refers_to(x : CirExpr?; name : string) : bool {
    if (x == null) {
        return false
    }
    if (x.e == "ref" && x.name == name || refers_to(x.a, name) || refers_to(x.b, name) || refers_to(x.c, name) || refers_to(x.fn, name)) {
        return true
    }
    for (arg in x.args) {
        if (refers_to(arg, name)) {
            return true
        }
    }
    return false
}

// body `body` opened with an expression statement per entry expression of `entry`, in parameter
// order, each at the body's `{`; `entry` is taken
def private open_with_entry(var body : CirStmt?; var entry : array<CirExpr?>) {
    var opened <- [for (x in entry); new CirStmt(s = "expr", e = x, loc = body.loc); where x != null]
    entry |> clear()
    if (!empty(opened)) {
        opened |> push_from(body.body)
        body.body <- opened
    }
}

def dump_decl(var d : Dumper; js : JsonValue?) : CirDecl? {
    let at = loc_of(d, js)
    let kind = node_kind(js)
    let c_name = js?["name"] ?? ""
    let storage = js?["storageClass"] ?? ""
    // a declaration without `static` after a `static` one keeps its internal linkage (C11 6.2.2p4)
    let is_static = storage == "static" || key_exists(d.linkage_names, c_name)
    if (is_static) {
        d.linkage_names[c_name] = "{d.tu_prefix}__{c_name}"
    }
    let name = linkage_name(d, c_name)
    d.decl_names[js?["id"] ?? ""] = name
    if (kind == "FunctionDecl") {
        let t = node_type(d, js, at)
        if (t < 0) {
            return null
        }
        var fn = new CirDecl(k = "func", name = name, c_name = c_name, t = t, is_static = is_static, loc = at)
        // a prototype (a block-scope one among them) leaves the function being dumped alone
        let defines = has_child_kind(js, "CompoundStmt")
        if (defines) {
            d.current_fn = c_name
            d.fp_constrained = fn_constrained(js)
            d.local_read_folds |> clear()
            d.local_const_values |> clear()
            d.static_values |> clear()
            d.fn_all_locals <- local_names(js)
            d.fn_extern_names |> clear()
            collect_block_externs(js, d.fn_extern_names)
        }
        let done = dump_fn_children(d, js, fn, defines)
        if (defines) {
            d.current_fn = ""
        }
        if (!done) {
            delete_decl(fn)
            return null
        }
        return fn
    }
    if (kind == "VarDecl") {
        let t = node_type(d, js, at)
        if (t < 0) {
            return null
        }
        var ok = true
        let init = initializer_of(d, js, at, t, false, ok)
        if (!ok) {
            return null
        }
        var g = new CirDecl(k = "global", name = name, c_name = c_name, t = t, is_static = is_static, is_extern = storage == "extern" && init < 0, loc = at)
        if (!enum_dims(d, node_key(d, js), t, at, g.dims)) {
            delete_decl(g)
            return null
        }
        if (init >= 0) {
            g.init = dump_static_initializer(d, js, init, t)
            if (g.init == null) {
                delete_decl(g)
                return null
            }
        }
        return g
    }
    fail(d, kind == "FileScopeAsmDecl" ? "a file-scope asm is machine code outside any function; no emulation exists in the das runtime" : "unsupported declaration `{kind}`", at)
    return null
}


// one record or enum definition as the layout guard compares it: `key` names it across two parses
// of the unit (its tag, the path through its owner for an unnamed record nested in a record, else
// its place), `loc` is its `cursor_key`, `signature` everything of its layout
struct LayoutEntry {
    key : string
    loc : string
    signature : string
}

// the definitions of one parse of the unit, by place and by key, and how often each tag is defined
struct LayoutSet {
    entries : array<LayoutEntry>
    by_loc : table<string; int>
    by_key : table<string; int>
    tag_count : table<string; int>
}

// a record or an enum the dump lays out: its `cursor_key`, its spelling and its place
struct LaidOut {
    loc : string
    name : string
    at : CirLoc
}

let private TAG_KEY = "tag "

// the brackets of a definition's place inside a signature, until its key takes the place
let private PLACE_OPEN = "<<"
let private PLACE_CLOSE = ">>"

// what stands before an enum's underlying type in its signature
let private ENUM_OF = ", of "

// `spelling` with the place of every unnamed record or enum it names cut out: `(unnamed at
// f:l:c)` and `(anonymous at f:l:c)` are `(unnamed)`, so a spelling reads alike wherever the
// definition stands
def private placeless(spelling : string) : string {
    var cut_from, cut_to : array<int>
    for (opening in ["(unnamed ", "(anonymous "]) {
        var at = find(spelling, opening)
        while (at >= 0) {
            let close = find(spelling, ")", at)
            break if (close < 0)
            cut_from |> push(at)
            cut_to |> push(close)
            at = find(spelling, opening, close)
        }
    }
    if (empty(cut_from)) {
        return spelling
    }
    return build_string() $(var w) {
        for (i, ch in count(), spelling) {
            var inside = false
            for (from, to in cut_from, cut_to) {
                inside ||= i >= from && i <= to
                if (i == from) {
                    w |> write("(unnamed)")
                }
            }
            if (!inside) {
                w |> write_char(ch)
            }
        }
    }
}

// the first named field record `c` makes visible, through its anonymous members; "" for none
def private visible_field(var c : CXCursor) : string {
    var name : string
    clang_visitChildren(c) $(var fc, _fp) {
        let kind = clang_getCursorKind(fc)
        if (kind == CXCursorKind.FieldDecl) {
            name = string(clang_getCursorSpelling(fc))
        } elif ((kind == CXCursorKind.StructDecl || kind == CXCursorKind.UnionDecl) && clang_Cursor_isAnonymousRecordDecl(fc) != 0u) {
            name = visible_field(fc)
        }
        return empty(name) ? CXChildVisitResult.Continue : CXChildVisitResult.Break
    }
    return name
}

// one member of record `owner` in its signature: an anonymous member its bit offset, by a name
// it makes visible; a field its name, bit offset, bitfield width, canonical type, and the size
// and alignment of that type
def private member_signature(var d : Dumper; var owner : CXType; var fc : CXCursor) : string {
    if (clang_getCursorKind(fc) != CXCursorKind.FieldDecl) {
        let name = visible_field(fc)
        var inner = clang_getCursorType(fc)
        let outer_off = empty(name) ? -1l : clang_Type_getOffsetOf(owner, name)
        let inner_off = empty(name) ? 0l : clang_Type_getOffsetOf(inner, name)
        return "(anonymous)@{outer_off < 0l ? -1l : outer_off - inner_off}"
    }
    let name = string(clang_getCursorSpelling(fc))
    let bit_off = clang_Cursor_getOffsetOfField(fc)
    let width = clang_Cursor_isBitField(fc) != 0u ? ":{clang_getFieldDeclBitWidth(fc)}" : ""
    var canonical = clang_getCanonicalType(clang_getCursorType(fc))
    let raw = string(clang_getTypeSpelling(canonical))
    let spelling = placeless(raw)
    let size = clang_Type_getSizeOf(canonical)
    let align = clang_Type_getAlignOf(canonical)
    // an unnamed record or enum as the type, an array's element or a pointer's target: which one, by the place of its definition until
    // `name_unnamed_types` puts its key there
    var which : string
    if (spelling != raw) {
        // through arrays and pointers, to the type that has a declaration
        var element = canonical
        var through = true
        while (through) {
            if (element.kind == CXTypeKind.ConstantArray || element.kind == CXTypeKind.IncompleteArray) {
                element = clang_getCanonicalType(clang_getArrayElementType(element))
            } elif (element.kind == CXTypeKind.Pointer) {
                element = clang_getCanonicalType(clang_getPointeeType(element))
            } else {
                through = false
            }
        }
        var declared = clang_getTypeDeclaration(element)
        // a function type that names an unnamed record has no declaration of its own
        if (clang_getCursorKind(declared) != CXCursorKind.NoDeclFound) {
            which = "{PLACE_OPEN}{cursor_key(d, declared)}{PLACE_CLOSE}"
        }
    }
    return "{name}@{bit_off}{width} `{spelling}`{which} {size}/{align}"
}

// every place `member_signature` left in a signature of `layouts` replaced by the key of the
// definition there, so an unnamed record as a member's type is signed by the record it is
def private name_unnamed_types(var layouts : LayoutSet) {
    for (entry in layouts.entries) {
        var open = find(entry.signature, PLACE_OPEN)
        continue if (open < 0)
        entry.signature = build_string() $(var w) {
            var from = 0
            while (open >= 0) {
                let close = find(entry.signature, PLACE_CLOSE, open)
                let place = slice(entry.signature, open + length(PLACE_OPEN), close)
                // the place is that of an unnamed type's declaration, which C can only write as its
                // definition, and `collect_layouts` holds every definition under the unit; were one
                // missing, the index below is out of range and stops the conversion
                let named = layouts.by_loc?[place] ?? -1
                w |> write(slice(entry.signature, from, open))
                w |> write(" = {layouts.entries[named].key}")
                from = close + length(PLACE_CLOSE)
                open = find(entry.signature, PLACE_OPEN, from)
            }
            w |> write(slice(entry.signature, from))
        }
    }
}

// adds the definition at `c` to `layouts` under `key`
def private add_layout(var layouts : LayoutSet; key, loc, signature : string) {
    let idx = length(layouts.entries)
    layouts.entries |> push(LayoutEntry(key = key, loc = loc, signature = signature))
    layouts.by_loc[loc] = idx
    layouts.by_key[key] = idx
    if (key |> starts_with(TAG_KEY)) {
        layouts.tag_count[key]++
    }
}

// every record and enum definition under `c` into `layouts`, external headers' included; `owner`
// is the key of the record `c` is, "" when it is none
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#layout-guard")]
def private collect_layouts(var d : Dumper; var c : CXCursor; owner : string; var layouts : LayoutSet) {
    var nested = 0
    clang_visitChildren(c) $(var kid, _parent) {
        let kind = clang_getCursorKind(kid)
        let is_record = kind == CXCursorKind.StructDecl || kind == CXCursorKind.UnionDecl
        if ((!is_record && kind != CXCursorKind.EnumDecl) || clang_isCursorDefinition(kid) == 0u) {
            collect_layouts(d, kid, "", layouts)
            return CXChildVisitResult.Continue
        }
        let spelling = own_spelling(d, kid, kind == CXCursorKind.EnumDecl ? "enum" : kind == CXCursorKind.UnionDecl ? "union" : "struct")
        let unnamed = find(spelling, "(anonymous ") >= 0 || find(spelling, "(unnamed ") >= 0
        // the ordinal counts the owner's unnamed records alone: a named one beside them has its tag
        let ordinal = nested
        nested += is_record && unnamed ? 1 : 0
        let loc = cursor_key(d, kid)
        if (key_exists(layouts.by_loc, loc)) {
            // met before, as its owner's member or under a statement
            return CXChildVisitResult.Continue
        }
        var ct = clang_getCursorType(kid)
        let size = clang_Type_getSizeOf(ct)
        let align = clang_Type_getAlignOf(ct)
        let key = !unnamed ? TAG_KEY + spelling : is_record && !empty(owner) ? "{owner}/{ordinal}" : "at {loc}"
        if (!is_record) {
            var underlying = clang_getEnumDeclIntegerType(kid)
            let of_type = string(clang_getTypeSpelling(clang_getCanonicalType(underlying)))
            add_layout(layouts, key, loc, "size {size}, align {align}{ENUM_OF}`{of_type}`")
            return CXChildVisitResult.Continue
        }
        var inscope members : array<string>
        clang_visitChildren(kid) $(var fc, _fp) {
            let fk = clang_getCursorKind(fc)
            let anonymous = (fk == CXCursorKind.StructDecl || fk == CXCursorKind.UnionDecl) && clang_Cursor_isAnonymousRecordDecl(fc) != 0u
            if (fk == CXCursorKind.FieldDecl || anonymous) {
                members |> push(member_signature(d, ct, fc))
            }
            return CXChildVisitResult.Continue
        }
        add_layout(layouts, key, loc, "size {size}, align {align}, members {join(members, ", ")}")
        collect_layouts(d, kid, key, layouts)
        return CXChildVisitResult.Continue
    }
}

// whether two enum signatures agree in all that stands before the underlying type
def private same_but_enum_type(ours, theirs : string) : bool {
    let at = find(ours, ENUM_OF)
    return at >= 0 && at == find(theirs, ENUM_OF) && slice(ours, 0, at) == slice(theirs, 0, at)
}

// the entry of `theirs` that is `ours`'s twin: by key when the tag the key starts with is defined
// once in each parse, else by place; -1 for none
def private twin_layout(layouts, theirs : LayoutSet; ours : LayoutEntry) : int {
    let slash = find(ours.key, "/")
    let root = slash < 0 ? ours.key : slice(ours.key, 0, slash)
    let once = root |> starts_with(TAG_KEY) && (layouts.tag_count?[root] ?? 0) == 1 && (theirs.tag_count?[root] ?? 0) == 1
    return once ? theirs.by_key?[ours.key] ?? -1 : theirs.by_loc?[ours.loc] ?? -1
}

//! The refusal of a unit of `definitions` records and enums whose second parse, with clang's own
//! predefined macros back, gave a translation unit or (`has_unit` false) none: "" when it gave
//! one, and when the first pass laid nothing out, so that nothing was to compare (a main file
//! clang cannot open: the dump's own clang run names it).
def second_parse_refusal(has_unit : bool; definitions : int; c_path : string) : string =>
    has_unit || definitions == 0 ? "" : "{c_path}: the layout guard's parse with clang's own predefined macros gave no translation unit, so none of {definitions} layouts can be compared"

// The layout guard: every record the dump lays out, an external header's the program holds by
// value included, and every enum it defines has one layout under `frontend`, the dumper's flags,
// and with clang's own predefined macros back (`frontend` less `-undef`, then `inputs`). A
// definition whose signature differs, or that the second parse lacks, fails the dump: a layout
// attribute behind a test of a name the table does not hold would otherwise be lost with no error.
//
// The comparison runs in `compare_layouts`, after the second parse's recursive walk has returned:
// its frame never sits under that walk's, which das's default context stack holds with room to
// spare only when every frame below the walk is small.
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#layout-guard")]
def private check_layouts(var d : Dumper; frontend : array<string>; inputs : array<string>) {
    var inscope theirs : LayoutSet
    var stopped : string
    let has_unit = second_parse_layouts(d, frontend, inputs, theirs, stopped)
    d.error = second_parse_refusal(has_unit, length(d.records) + length(d.enums), d.c_path)
    if (empty(d.error)) {
        compare_layouts(d, theirs, stopped)
    }
}

// the layouts of the main file parsed with `frontend` less `-undef`, then `inputs`, into
// `theirs`, and the first error that parse met into `stopped`; false when clang gave no
// translation unit
def private second_parse_layouts(var d : Dumper; frontend : array<string>; inputs : array<string>; var theirs : LayoutSet; var stopped : string&) : bool {
    var args <- [for (flag in frontend); flag; where flag != "-undef"]
    args |> push_from(inputs)
    var idx = clang_createIndex(0, 0)
    var unit = clang_parseTranslationUnit(idx, d.clang_names.main, unsafe(addr(args[0])), length(args), null, 0u, 0u)
    if (unit != null) {
        for (i in urange(clang_getNumDiagnostics(unit))) {
            var diag = clang_getDiagnostic(unit, i)
            let severity = clang_getDiagnosticSeverity(diag)
            if (empty(stopped) && (severity == CXDiagnosticSeverity.Error || severity == CXDiagnosticSeverity.Fatal)) {
                stopped = diagnostic_text(d, diag)
            }
            clang_disposeDiagnostic(diag)
        }
        collect_layouts(d, clang_getTranslationUnitCursor(unit), "", theirs)
        name_unnamed_types(theirs)
        clang_disposeTranslationUnit(unit)
    }
    clang_disposeIndex(idx)
    return unit != null
}

// every record and enum the first pass laid out against its twin in `theirs`, the second parse's
// layouts; `stopped` is the first error that parse met. Never inlined: inlined, its locals would
// widen `check_layouts`'s frame, which stands under the second parse's recursive walk
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#layout-guard"), never_inline]
def private compare_layouts(var d : Dumper; theirs : LayoutSet; stopped : string) {
    let hint = "a sidecar `defines` entry selects the arm for both"
    // records, then enums, each in the order the first pass met them: the first refusal is the same every run
    var inscope laid_out : array<LaidOut>
    laid_out |> resize(length(d.records) + length(d.enums))
    for (instance, ridx in keys(d.record_by_loc), values(d.record_by_loc)) {
        laid_out[ridx] = LaidOut(loc = slice(instance, 0, rfind(instance, "#")), name = d.records[ridx].c_spelling, at = d.records[ridx].at)
    }
    for (instance, eidx in keys(d.enum_by_loc), values(d.enum_by_loc)) {
        // the guard's layouts are by location: every instance there is checked against it
        let loc = slice(instance, 0, rfind(instance, "#"))
        laid_out[length(d.records) + eidx] = LaidOut(loc = loc, name = d.enums[eidx].spelling, at = d.enum_ats?[instance] ?? CirLoc())
    }
    for (item in laid_out) {
        // a record met twice has one place; clang's own builtin record (`__va_list_tag`) stands in
        // no file and is the same under any macros
        continue if (empty(item.loc) || empty(item.at.file))
        let mine = d.layouts.by_loc?[item.loc] ?? -1
        if (mine < 0) {
            fail(d, "`{item.name}`: the layout guard found no definition at its place", item.at)
            continue
        }
        assume ours = d.layouts.entries[mine]
        let twin = twin_layout(d.layouts, theirs, ours)
        if (twin < 0) {
            let why = empty(stopped) ? "" : " (that pass met an error: {stopped})"
            fail(d, "`{item.name}` is defined under the dialect's predefined macros and not under clang's own{why}; {hint}", item.at)
        } elif (theirs.entries[twin].signature != ours.signature) {
            // an enum of one size and alignment differs in its underlying type alone
            let type_alone = same_but_enum_type(ours.signature, theirs.entries[twin].signature)
            let what = type_alone ? "its underlying type, and with it the sign of its values, changes behind a compiler test" : "a layout attribute behind a compiler test"
            fail(d, "`{item.name}` is laid out as [{ours.signature}] under the dialect's predefined macros and as [{theirs.entries[twin].signature}] under clang's own: {what}; {hint}", item.at)
        }
    }
}

// C allows several file-scope declarations of one object (tentative definitions); the one
// with the initializer wins and the others add nothing
def private merge_tentative(var d : Dumper; var cd : CirDecl?) : bool {
    for (idx in range(length(d.tu.decls))) {
        var prev = d.tu.decls[idx]
        if (prev.k == "global" && prev.name == cd.name) {
            if (cd.init != null && prev.init == null) {
                prev.init = cd.init
                cd.init = null
            }
            if (prev.is_extern && !cd.is_extern) {
                // the definition's type completes an `extern` one's (`extern const char s[];`)
                prev.t = cd.t
                prev.dims <- cd.dims
            }
            prev.is_extern = prev.is_extern && cd.is_extern
            return false
        }
    }
    return true
}

//! The pinned clang: the libclang archive's own binary when `PATH_TO_LIBCLANG` is set
//! (`scripts/env.sh`), else whatever `clang` is on PATH.
def default_clang : string =>
    has_env_variable("PATH_TO_LIBCLANG") ? get_env_variable("PATH_TO_LIBCLANG") + "/bin/clang" : "clang"

// the version `clang --version` names of each clang this process has asked and that answered, by
// its path: the query runs once per clang, never per unit, and again after a failed one
var private clang_versions : table<string; string>

// the version the first line of `clang --version` of the clang at `clang` names after `clang
// version `, else that whole line ("" when the clang does not run or exits nonzero)
def private clang_version(clang : string) : string {
    if (!key_exists(clang_versions, clang)) {
        var out : string
        if (run_and_capture([clang, "--version"], out, 30.0) != 0) {
            return ""
        }
        let first = split(out, "\n")[0]
        let at = find(first, "clang version ")
        clang_versions[clang] = at < 0 ? first : split(slice(first, at + length("clang version ")), " ")[0]
    }
    return clang_versions?[clang] ?? ""
}

//! The LLVM version `VERSIONS.md` (repo root) pins for libclang, from its `libclang: LLVM <version>`
//! line, the one preflight's `env` gate reads; "" when the file or the line is missing.
def pinned_llvm_version : string {
    let at = get_line_info()
    let versions = path_join(dir_name(dir_name(get_full_file_name(string(at.fileInfo.name)))), "VERSIONS.md")
    for (line in split(stat(versions).is_reg ? fread(versions) : "", "\n")) {
        if (line |> starts_with("libclang: LLVM ")) {
            return split(slice(line, length("libclang: LLVM ")), " ")[0]
        }
    }
    return ""
}

// the major version of the version `version`, its digits before the first `.`
def private major_of(version : string) : string => split(version, ".")[0]

//! Why a dump with the clang at `clang`, whose `--version` names `version` ("" when it did not
//! run), is refused under the pinned LLVM version `pinned`: "" when the two major versions agree;
//! else the dump would read another clang's AST and predefined state with no error.
def clang_version_refusal(clang, version, pinned : string) : string {
    if (!empty(pinned) && !empty(version) && major_of(version) == major_of(pinned)) {
        return ""
    }
    let pin = empty(pinned) ? "no version (VERSIONS.md names no `libclang: LLVM` line)" : "LLVM {pinned}"
    let clang_is = empty(version) ? "failed to run `--version` (it did not start, exited nonzero or timed out)" : "is version {version}"
    return "the clang `{clang}` {clang_is}, and VERSIONS.md pins {pin} for libclang: a dump needs the pin's major version; set PATH_TO_LIBCLANG to the pinned archive (`. scripts/env.sh`), whose bin/clang the converter then runs"
}

//! `clang_version_refusal` of the clang at `clang` under `VERSIONS.md`'s pin: every dump runs it
//! before clang does, and asks each clang its version once a process.
[arch(at="ARCHITECTURE_DUMPER_TAGS.md#clang-pin")]
def pinned_clang_refusal(clang : string) : string => clang_version_refusal(clang, clang_version(clang), pinned_llvm_version())

//! The flags of every clang run of the dumper's frontend besides the target, the macros and the
//! include path: plain `char` is unsigned under both dialects, and no warning is read.
let DUMPER_FLAGS <- ["-funsigned-char", "-w"]

//! The flag that lays `long double` out as the C-IR's `double` (`docs/c-ir-spec.md`), so that every
//! value clang computes of the type - a literal's reading, a fold, an integer constant expression
//! with such an operand, its size - is the `double` one, the native build's under the same flag.
let LINUX_LONG_DOUBLE = "-mlong-double-64"

//! The flags every clang run of the dumper's frontend starts with: `target`'s triple,
//! `DUMPER_FLAGS`, `-undef`, which drops clang's own predefined macros, `LINUX_LONG_DOUBLE` but
//! under msvc, whose `long double` is a `double` already, the entries of the
//! predefined-macro table file `table_path` as `-D<entry>` each in the table's order, then
//! `-nostdinc` and the own libc headers' folder `include_dir`, canonical, as the one `-isystem`
//! directory. `error` names a table that is missing or malformed, or a folder that is missing.
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#predefined")]
def frontend_flags(target : CirTarget; table_path, include_dir : string; var error : string&) : array<string> {
    var flags : array<string>
    let entries <- read_predefined(table_path, error)
    if (!empty(error)) {
        return <- flags
    }
    if (!stat(include_dir).is_dir) {
        error = "{include_dir}: no such folder of the own libc headers"
        return <- flags
    }
    let headers = get_full_file_name(include_dir)
    flags |> push_from(["-target", target.triple], DUMPER_FLAGS, ["-undef"])
    if (!is_msvc(target)) {
        flags |> push(LINUX_LONG_DOUBLE)
    }
    flags |> push_from([for (entry in entries); "-D{entry}"], ["-nostdinc", "-isystem", headers])
    return <- flags
}

//! The environment variables clang reads include folders from, `-nostdinc` or not, and searches
//! before the `-isystem` folder.
let INCLUDE_VARIABLES <- ["CPATH", "C_INCLUDE_PATH"]

//! Why a clang run of the dumper is refused when the environment variable `name` holds `value`:
//! "" for an empty one; else the folders it names would be searched before the own libc headers,
//! and a host libc found there would replace them with no error.
def include_variable_refusal(name, value : string) : string =>
    empty(value) ? "" : "the environment variable {name} is set ({value}): clang would search its folders before the own libc headers; unset it and name a program's include folders in the sidecar's `include_dirs`"

//! `frontend_flags` of `target` over its dialect's table and the own libc headers' folder;
//! `error` also names a set variable of `INCLUDE_VARIABLES`.
[arch(at="ARCHITECTURE_DUMPER.md#file-policy")]
def dumper_frontend_flags(target : CirTarget; var error : string&) : array<string> {
    for (name in INCLUDE_VARIABLES) {
        error = include_variable_refusal(name, has_env_variable(name) ? get_env_variable(name) : "")
        if (!empty(error)) {
            return <- array<string>()
        }
    }
    return <- frontend_flags(target, predefined_table(target), own_include_dir(), error)
}

//! How clang, run from the program root, names the unit's files, and the names the converter reads
//! them by: `main`, the main file as clang is given it, is read as `c_path`; a name `prefixes` starts
//! (a folder's, `/`-ended, as clang names it against as the converter spells it, the longest first)
//! is read under the converter's folder, and named in a message under `shown`, that folder as clang
//! run from the converter's folder names it (`./R/cfg/` for a forced include `R/cfg/force.h`); any
//! other relative name under `root`, the root as the converter spells it; an absolute name or a
//! buffer's (`<built-in>`) as clang gives it. `command_lines` counts the frontend's own `-D` lines
//! that open `<command line>`.
struct ClangNames {
    main : string
    c_path : string
    root : string
    command_lines : int
    prefixes : array<tuple<clang : string; given : string; shown : string>>
}

//! The name the converter reads the file clang names `name` by (`ClangNames`), or with `shown` the
//! name clang's own message gives it run from the converter's folder; clang names it as the
//! program's own build from the root does, `__FILE__`'s text.
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#file-macro")]
def private clang_name(names : ClangNames; name : string; shown : bool = false) : string {
    if (empty(names.main) || empty(name) || starts_with(name, "<") || is_absolute(name)) {
        return name
    } elif (name == names.main) {
        return names.c_path
    }
    for (prefix in names.prefixes) {
        return "{shown ? prefix.shown : prefix.given}{slice(name, length(prefix.clang))}" if (starts_with(name, prefix.clang))
    }
    return empty(names.root) ? name : "{names.root}/{name}"
}

// the word `clang_formatDiagnostic` gives a diagnostic of `severity`
def private severity_word(severity : CXDiagnosticSeverity) : string {
    if (severity == CXDiagnosticSeverity.Fatal) {
        return "fatal error"
    } elif (severity == CXDiagnosticSeverity.Error) {
        return "error"
    } elif (severity == CXDiagnosticSeverity.Warning) {
        return "warning"
    }
    return severity == CXDiagnosticSeverity.Note ? "note" : "ignored"
}

// libclang's diagnostic `diag` as clang words it with the default options: its place the presumed
// one (a macro's expansion, a `#line` name and line, `<command line>` counted past the frontend's own
// lines), a file's own name read as `d` reads it (`clang_name`): the path as the converter was given
// it; a place inside an entry helper's text is the source's (`source_place`)
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#file-macro")]
def private diagnostic_text(d : Dumper; var diag : void?) : string {
    var loc = clang_getDiagnosticLocation(diag)
    var presumed : CXString
    var file : CXFile
    var line, column, file_line, unused : uint
    clang_getPresumedLocation(loc, safe_addr(presumed), safe_addr(line), safe_addr(column))
    let name = string(presumed)
    clang_getExpansionLocation(loc, safe_addr(file), safe_addr(file_line), safe_addr(unused), safe_addr(unused))
    // a `#line` name stays as written, even the file's own; the file's own place is read as given
    let own = file != null && line == file_line && name == string(clang_getFileName(file))
    let shown = own ? clang_name(d.clang_names, string(clang_getFileName(file)), true) : name
    var row = name == "<command line>" ? int(line) - d.clang_names.command_lines : int(line)
    var col = int(column)
    if (own) {
        let place = source_place(d, CirLoc(file = clang_name(d.clang_names, string(clang_getFileName(file))), line = row, col = col))
        row = place.line
        col = place.col
    }
    let at = empty(name) ? "" : "{shown}:{row}:{col}: "
    let option = string(clang_getDiagnosticOption(diag, null))
    let flag = empty(option) ? "" : " [{option}]"
    return "{at}{severity_word(clang_getDiagnosticSeverity(diag))}: {string(clang_getDiagnosticSpelling(diag))}{flag}"
}

// the text that starts an include-stack line of a clang child's diagnostics
let private INCLUDED_FROM = "In file included from "

//! The diagnostics `out` a clang child, run from the root, prints, the file each diagnostic line and
//! each `In file included from` line (and its `from` continuation) starts with named as `names` reads
//! it (`clang_name`): the path as the converter was given it; a name that reads no file is left as is.
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#file-macro")]
def clang_text(names : ClangNames; out : string) : string {
    var lines <- split(out, "\n")
    for (line in lines) {
        let indent = length(line) - length(strip_left(line))
        let lead = starts_with(line, INCLUDED_FROM) ? length(INCLUDED_FROM) : indent == 0 ? 0 : starts_with(slice(line, indent), "from ") ? indent + 5 : -1
        continue if (lead < 0)
        let end = file_name_end(line, lead)
        continue if (end < 0)
        let named = clang_name(names, slice(line, lead, end))
        if (stat(named).is_reg) {
            line = "{slice(line, 0, lead)}{clang_name(names, slice(line, lead, end), true)}{slice(line, end)}"
        }
    }
    return join(lines, "\n")
}

// the end of the file name of a diagnostic line `line` that starts at `lead`: the first `:` a line
// number and a `:` or `,` follow; -1 for none
def private file_name_end(line : string; lead : int) : int {
    let chars <- [for (ch in line); ch]
    for (at in range(lead + 1, length(chars))) {
        continue if (chars[at] != ':')
        var digit = at + 1
        while (digit < length(chars) && is_number(chars[digit])) {
            digit++
        }
        return at if (digit > at + 1 && digit < length(chars) && (chars[digit] == ':' || chars[digit] == ','))
    }
    return -1
}

// the sidecar's `defines`, `include_dirs` and `include_files` as clang flags run from the root
// spelled `root`, `-D<entry>`, `-I<dir>` and `-include <file>` each, every path as the build from the
// root spells it; a forced include an include folder finds by its name past that folder, as the
// native build's `-include cfg.h -Iinc`. `names` gets the prefix of each folder clang names a file
// under: the main file's, each include folder's and each forced include's. `overlay`, the YAML of
// the re-dump's overlay (`redump_with_entries`), is `-ivfsoverlay <overlay>`
def private input_flags(inputs : DumpInputs; overlay, c_path, root, program_dir : string; var names : ClangNames) : array<string> {
    var flags <- [for (entry in inputs.defines); "-D{entry}"]
    flags |> push_from([for (dir in inputs.include_dirs); "-I{from_root(dir, root, program_dir)}"])
    let main_folder = main_spelling(dir_name(c_path), root, program_dir)
    let main_given = empty(dir_name(c_path)) ? "." : dir_name(c_path)
    var folders <- [(clang = empty(main_folder) ? spelled_absolute(dir_name(c_path)) : main_folder, given = main_given, shown = main_given)]
    folders |> push_from([for (dir in inputs.include_dirs); (clang = from_root(dir, root, program_dir), given = dir, shown = dir)])
    flags |> reserve(length(flags) + 2 * length(inputs.include_files))
    for (file, at in inputs.include_files, count()) {
        let dir = at < length(inputs.include_found_in) ? inputs.include_found_in[at] : ""
        let past = empty(dir) || empty(root_spelling(dir, root, program_dir)) ? "" : slice(file, length(trim_suffix(dir, "/")) + 1)
        let arg = empty(past) ? from_root(file, root, program_dir) : past
        flags |> push("-include")
        flags |> push(arg)
        // clang names a forced include it finds from the root `./<arg>`, one an include folder finds
        // under that folder, and the headers beside it alike
        let named = !empty(past) ? "{trim_suffix(from_root(dir, root, program_dir), "/")}/{past}" : is_absolute(arg) ? arg : "./{arg}"
        // and clang run from the converter's folder given `-include <file>` names it `./<file>`
        folders |> push((clang = dir_name(named), given = dir_name(file), shown = !empty(past) || is_absolute(file) ? dir_name(file) : find(file, "/") < 0 ? "." : "./{dir_name(file)}"))
    }
    for (folder in folders) {
        let clang = "{trim_suffix(folder.clang, "/")}/"
        if (!is_absolute(clang) && !has_value([for (prefix in names.prefixes); prefix.clang], clang)) {
            names.prefixes |> push((clang = clang, given = "{trim_suffix(folder.given, "/")}/", shown = "{trim_suffix(folder.shown, "/")}/"))
        }
    }
    sort(names.prefixes) <| cmp_by(-length(_.clang))
    if (!empty(overlay)) {
        flags |> push_from(["-ivfsoverlay", overlay])
    }
    return <- flags
}

// the passes over the dump `js` before its declarations are dumped, in a frame of their own: their
// locals stay off the stack of the recursive dump `dump_top_level` runs
def private prepare_top_level(var d : Dumper; js : JsonValue?) {
    let top = js?["inner"]
    // clang declares a library function implicitly where the unit first names it, a block-scope
    // declaration's after the function holding it
    for (idx in range(child_count(js))) {
        let decl = (top as _array)[idx]
        if ((decl?["isImplicit"] ?? false) && node_kind(decl) == "FunctionDecl" && has_child_kind(decl, "BuiltinAttr")) {
            d.library_decls[decl?["id"] ?? ""] = decl?["type"]?["qualType"] ?? ""
        }
    }
    for (idx in range(child_count(js))) {
        let decl = (top as _array)[idx]
        if (in_program(d, loc_of(d, decl).file)) {
            number_instances(d, decl)
            if (!empty(d.expr_counts)) {
                number_typed_exprs(d, decl, "")
            }
        }
    }
    for (idx in range(child_count(js))) {
        let decl = (top as _array)[idx]
        if (d.entry_pass && node_kind(decl) == "FunctionDecl" && starts_with(decl?["name"] ?? "", ENTRY_HELPER)) {
            d.entry_helpers[decl?["name"] ?? ""] = unsafe(reinterpret<JsonValue?>(decl))
        }
    }
}

// whether the top-level declaration `decl` is an entry helper of the re-dump's overlay
def private is_entry_helper(d : Dumper; decl : JsonValue?) : bool =>
    key_exists(d.entry_helpers, decl?["name"] ?? "")

// the top-level declarations of the dump `js` the program owns, dumped into `d.tu.decls`; a `.c`
// file outside the program root fails the dump naming it
def private dump_top_level(var d : Dumper; js : JsonValue?) {
    prepare_top_level(d, js)
    let top = js?["inner"]
    for (idx in range(child_count(js))) {
        let decl = (top as _array)[idx]
        let at = loc_of(d, decl)
        if ((decl?["isImplicit"] ?? false) || is_entry_helper(d, decl)) {
            continue
        }
        if (!in_program(d, at.file)) {
            if (at.file |> ends_with(".c")) {
                fail(d, "{at.file} is a C file outside the program root {d.program_dir}: its definitions would stay external; the sidecar's `program_root` widens the root", at)
                break
            }
            continue
        }
        break if (!note_library_redeclaration(d, decl, at) || !check_attributes(d, decl))
        let kind = node_kind(decl)
        if (kind == "RecordDecl" || kind == "EnumDecl" || kind == "TypedefDecl") {
            break if (!dump_type_decl(d, decl))
            continue
        }
        // a file-scope `;` (`;;`, or the `;` after a function's `}`) declares nothing, and a
        // `_Static_assert` clang has already checked (wasm3's table sizes) leaves nothing to run
        if (kind == "EmptyDecl" || kind == "StaticAssertDecl") {
            continue
        }
        var cd = dump_decl(d, decl)
        if (cd == null) {
            break
        }
        if (cd.k == "global" && !merge_tentative(d, cd)) {
            delete_decl(cd)
            continue
        }
        d.tu.decls |> push(cd)
    }
}

// a declaration of a library function clang knows (`strlen`) whose type is not the library's
// (C99 6.2.7 leaves it undefined; clang calls the library function): another integer result, not
// `_Bool`, is recorded, so a call converts the library's result as clang's does; any other
// difference fails closed, a K&R declaration (`int strlen();`) differing in its result alone. A
// definition of the name makes it the program's function
def private note_library_redeclaration(var d : Dumper; decl : JsonValue?; at : CirLoc) : bool {
    let name = decl?["name"] ?? ""
    if (node_kind(decl) != "FunctionDecl") {
        return true
    }
    if (has_child_kind(decl, "CompoundStmt")) {
        d.library_results |> erase(name)
        return true
    }
    let library = d.library_decls?[decl?["previousDecl"] ?? ""] ?? ""
    if (empty(library) || has_child_kind(decl, "BuiltinAttr")) {
        return true
    }
    let own_spelling = type_spelling(d, decl?["type"])
    let lib_t = type_from_qual(d, library, at)
    let own_t = type_from_qual(d, own_spelling, at)
    if (lib_t < 0 || own_t < 0) {
        return false
    }
    assume lib = d.tu.types[lib_t]
    assume own = d.tu.types[own_t]
    // `int strlen()` declares no parameters, so only the result tells it from the library's
    let prototyped = !(own_spelling |> ends_with("()"))
    if (prototyped && (own.variadic != lib.variadic || length(own.params) != length(lib.params) || has_value([for (p, q in own.params, lib.params); !library_parameter(d, p, q)], true))) {
        fail(d, "`{name}` declared with other parameters than the C library's `{library}` is not lowered (C99 6.2.7)", at)
        return false
    }
    if (own.ret != lib.ret) {
        if (!library_integer(d, own.ret) || !library_integer(d, lib.ret)) {
            fail(d, "`{name}` declared with another result than the C library's `{library}`, other than one integer for another, is not lowered (C99 6.2.7)", at)
            return false
        }
        d.library_results[name] = lib.ret
        if (!prototyped) {
            d.library_unprototyped |> insert(name)
        }
    }
    return true
}

// a parameter a redeclaration may give a library function's: its own type, or a data pointer for
// one (`const char *` for `memcmp`'s `const void *`, gcc-torture 20050502-2), passed alike
def private library_parameter(d : Dumper; own, lib : int) : bool {
    if (own == lib) {
        return true
    }
    let own_k = d.tu.types[own].k
    let lib_k = d.tu.types[lib].k
    return own_k == "ptr" && lib_k == "ptr" && d.tu.types[d.tu.types[own].to].k != "func" && d.tu.types[d.tu.types[lib].to].k != "func"
}

// an integer result a redeclared library function converts, `_Bool` excluded
def private library_integer(d : Dumper; t : int) : bool => d.tu.types[t].k == "int" && d.tu.types[t].spell != "_Bool" && d.tu.types[t].spell != "bool"

// the value of a library function the unit redeclares with another result
// (`note_library_redeclaration`): a static wrapper of the declared type, `<name>__fn`, made once,
// whose body converts the library's result as a direct call does
def private library_value(var d : Dumper; name : string; t : int; at : CirLoc) : CirExpr? {
    if (key_exists(d.library_unprototyped, name)) {
        fail(d, "the value of `{name}`, declared without a prototype and with another result than the C library's, is not lowered", at)
        return null
    }
    if (!key_exists(d.library_wrappers, name)) {
        let ret_t = d.tu.types[t].ret
        let c_name = free_name(d.file_scope_names, "{name}__fn")
        let wrapper = "{d.tu_prefix}__{c_name}"
        d.library_wrappers[name] = wrapper
        var fn = new CirDecl(k = "func", name = wrapper, c_name = c_name, t = t, is_static = true, loc = at)
        var call = new CirExpr(e = "call", t = d.library_results?[name] ?? -1, fn = new CirExpr(e = "ref", t = t, name = name))
        fn.params |> reserve(length(d.tu.types[t].params))
        call.args |> reserve(length(d.tu.types[t].params))
        for (idx in range(length(d.tu.types[t].params))) {
            let p = d.tu.types[t].params[idx]
            fn.params |> push(CirParam(name = "a{idx}", t = p))
            call.args |> push(new CirExpr(e = "ref", t = p, name = "a{idx}"))
        }
        var body = new CirStmt(s = "compound", loc = at)
        var ret = new CirStmt(s = "return", loc = at, e = new CirExpr(e = "cast", t = ret_t, cast_kind = "IntegralCast", a = call))
        body.body |> push(ret)
        fn.body = body
        d.tu.decls |> push(fn)
    }
    return new CirExpr(e = "ref", t = t, name = d.library_wrappers?[name] ?? "")
}

// a fresh dumper in place of `d`, set to read the unit again through an overlay whose copies
// open each definition with its parameters' size expressions (`register_entry_sizes`): its
// `entry_overlay`, and the overlay's folder `entry_dir`, which lives until the dump ends; in a
// frame of its own, popped before `dump_tu` reads and dumps the unit again at the level the first
// read ran at; false on an error
[arch(at="ARCHITECTURE_DUMPER_SIZES.md#entry-sizes")]
def private redump_with_entries(var d : Dumper) : bool {
    var dir_error : string
    let dir = create_temp_directory("c2das_entry", dir_error)
    if (!empty(dir_error)) {
        d.error = "the folder of the entry statements' overlay: {dir_error}"
        return false
    }
    var fresh = new Dumper
    let yaml = write_entry_overlay(d, dir, *fresh)
    if (empty(yaml)) {
        d.error = empty(d.error) ? "cannot write the entry statements' overlay in {dir}" : d.error
        rmdir_rec(dir)
        unsafe {
            delete fresh
        }
        return false
    }
    for (name, text in keys(fresh.source_texts), values(fresh.source_texts)) {
        fresh.macro_texts[name] = text
        fresh.trait_texts[name] = text
        fresh.va_arg_texts[name] = text
    }
    fresh.entry_pass = true
    fresh.entry_dir = dir
    fresh.entry_overlay = yaml
    fresh.libclang_passes += d.libclang_passes
    d <- *fresh // nolint:PERF030 - the first pass's tables live as long as the one conversion
    unsafe {
        delete fresh
    }
    return true
}

//! Runs clang on `c_path` under the dialect `target` and `inputs`, and normalizes the dump into
//! `d`, a fresh `Dumper` the caller holds (about 3 KiB: on the heap where the caller runs under
//! das's default stack); `d.error` names the first unsupported construct, and the dump is then
//! partial.
def dump_tu(var d : Dumper; c_path : string; target : CirTarget; clang : string; inputs : DumpInputs) {
    var js = load_tu(d, c_path, target, clang, inputs)
    if (js == null && empty(d.error) && !empty(d.entry_sizes) && redump_with_entries(d)) {
        js = load_tu(d, c_path, target, clang, inputs)
    }
    if (js != null) {
        dump_top_level(d, js)
        d.tu.macros <- d.fn_macros.macros
        delete_json(js)
    }
    if (!empty(d.entry_dir)) {
        rmdir_rec(d.entry_dir)
    }
}

// the dump of `c_path` read and its locations and names collected into `d`, in a frame of its own:
// its locals stay off the stack of the recursive dump `dump_tu` runs next; null on an error and
// when the unit has entry statements to read again through (`redump_with_entries`)
def private load_tu(var d : Dumper; c_path : string; target : CirTarget; clang : string; inputs : DumpInputs) : JsonValue? {
    d.tu.cir = CIR_VERSION
    d.tu.target = target
    d.tu.tu = base_name(c_path)
    d.c_path = c_path
    d.cur_file = c_path
    // the caller's `new Dumper` leaves field initializers unrun
    d.member_record = -1
    let root = empty(inputs.program_root) ? dir_name(get_full_file_name(c_path)) : get_full_file_name(inputs.program_root)
    if (empty(root)) {
        d.error = "the program root `{inputs.program_root}` is no folder"
        return null
    }
    d.program_dir = root |> ends_with("/") ? root : root + "/"
    d.va_names |> insert(VA_BUILTIN)
    d.tu_prefix = ident_of(slice(d.tu.tu, 0, max(find(d.tu.tu, "."), 0)))
    d.tu.producer = "c2das-dumper-a 0.1 / clang {clang_version(clang)}"
    let frontend <- dumper_frontend_flags(target, d.error)
    if (!empty(d.error)) {
        return null
    }
    d.own_headers_dir = get_full_file_name(own_include_dir()) + "/"
    if (!in_program(d, c_path)) {
        d.error = "the main file {get_full_file_name(c_path)} is no file of the program: it lies outside the program root {d.program_dir} or under the own libc headers' folder {d.own_headers_dir}"
        return null
    }
    // clang runs as the program's own build from its root runs, every path spelled from the root,
    // so it names each file as that build's `__FILE__` does
    let spelled_root = empty(inputs.program_root) ? dir_name(c_path) : inputs.program_root
    d.clang_names = ClangNames(main = main_spelling(c_path, spelled_root, d.program_dir), c_path = c_path, root = trim_suffix(spelled_root, "/"),
        command_lines = length([for (flag in frontend); flag; where starts_with(flag, "-D") || starts_with(flag, "-U")]))
    var flags <- input_flags(inputs, d.entry_overlay, c_path, spelled_root, d.program_dir, d.clang_names)
    flags |> push("-working-directory")
    flags |> push(spelled_absolute(spelled_root))
    collect_records(d, clang, frontend, flags)
    if (!empty(d.error) || !empty(d.entry_sizes)) {
        return null
    }
    check_layouts(d, frontend, flags)
    if (!empty(d.error)) {
        return null
    }
    var out : string
    var dump_args <- [clang, "-Xclang", "-ast-dump=json", "-fsyntax-only"]
    dump_args |> push_from(frontend, flags, [d.clang_names.main])
    d.text_dump_args := dump_args
    d.text_dump_args[2] = "-ast-dump"
    let rc = run_and_capture(dump_args, out, 120.0)
    if (rc != 0) {
        d.error = "clang exited {rc}:\n{clang_text(d.clang_names, out)}"
        return null
    }
    d.json_bytes = long_length(out)
    var err : string
    var js = read_json(out, err)
    // the dump's text, the largest string of the conversion, freed once parsed: the string heap
    // keeps every other string until the process ends
    unsafe(delete_string(out))
    if (js == null) {
        d.error = "clang dump is not JSON: {err}"
        return null
    }
    var last : LocState
    complete_locs(js, last, d.clang_names)
    collect_va_ids(d, js)
    collect_aligned_typedefs(d, js)
    collect_convention_macros(d, js)
    collect_defined_names(d, js)
    find_macro_sites(d.fn_macros, d.canonical_files, js)
    return js
}

