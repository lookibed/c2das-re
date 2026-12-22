options gen2
options indenting = 4

module c_exprs public

require strings
require daslib/strings_boost
require c_floats public
require c_types public
require c_records public
require c_macros public
require c_diag_state
require ../converter/bit_units.das

//! The expressions of a unit as Dumper A writes them (`ARCHITECTURE_EXPRS.md`): each parser
//! expression a C-IR expression node whose `t` is its pool type, with every conversion clang makes
//! as a `cast` node of clang's `castKind` on the node clang puts it on. `c_exprs_use` turns the
//! pool types into table indices, in the order Dumper A interns them.

//! The binary operators whose parentheses from a macro expansion the C-IR keeps, as Dumper A
//! keeps them: a shift or a bitwise operator, whose precedence a reader misreads.
let private PAREN_KEPT_OPS <- {"shl", "shr", "band", "bor", "bxor"}

//! The builtin functions the builder types, each with its prototype as the pinned clang declares
//! it (`ARCHITECTURE_SUBSET.md` section 123): the result and parameter spellings `c_builtin` reads,
//! besides `size_t`, `uint64` (the dialect's 64-bit `unsigned long` or `unsigned long long`), a
//! leading `const` on the pointee, a trailing `*` and `restrict`; `custom` for one clang checks
//! itself, whose arguments take no conversion but to a value.
let BUILTIN_FUNCTIONS <- [
    (name = "__builtin_expect", ret = "long", params = ["long", "long"], variadic = false, custom = false),
    (name = "__builtin_abort", ret = "void", params = array<string>(), variadic = false, custom = false),
    (name = "__builtin_trap", ret = "void", params = array<string>(), variadic = false, custom = false),
    (name = "__builtin_unreachable", ret = "void", params = array<string>(), variadic = false, custom = false),
    (name = "__builtin_memset", ret = "void*", params = ["void*", "int", "size_t"], variadic = false, custom = false),
    (name = "__builtin_memcpy", ret = "void*", params = ["void*", "const void*", "size_t"], variadic = false, custom = false),
    (name = "__builtin_memcmp", ret = "int", params = ["const void*", "const void*", "size_t"], variadic = false, custom = false),
    (name = "__builtin_strcmp", ret = "int", params = ["const char*", "const char*"], variadic = false, custom = false),
    (name = "__builtin_strlen", ret = "size_t", params = ["const char*"], variadic = false, custom = false),
    (name = "__builtin_strcpy", ret = "char*", params = ["char*", "const char*"], variadic = false, custom = false),
    (name = "__builtin_strncpy", ret = "char*", params = ["char*", "const char*", "size_t"], variadic = false, custom = false),
    (name = "__builtin_strchr", ret = "char*", params = ["const char*", "int"], variadic = false, custom = false),
    (name = "__builtin_printf", ret = "int", params = ["const char* restrict"], variadic = true, custom = false),
    (name = "__builtin_sprintf", ret = "int", params = ["char* restrict", "const char* restrict"], variadic = true, custom = false),
    (name = "__builtin_snprintf", ret = "int", params = ["char* restrict", "size_t", "const char* restrict"], variadic = true, custom = false),
    (name = "__builtin_malloc", ret = "void*", params = ["size_t"], variadic = false, custom = false),
    (name = "__builtin_alloca", ret = "void*", params = ["size_t"], variadic = false, custom = false),
    (name = "__builtin_free", ret = "void", params = ["void*"], variadic = false, custom = false),
    (name = "__builtin_prefetch", ret = "void", params = ["const void*"], variadic = true, custom = false),
    (name = "__builtin_abs", ret = "int", params = ["int"], variadic = false, custom = false),
    (name = "__builtin_copysign", ret = "double", params = ["double", "double"], variadic = false, custom = false),
    (name = "__builtin_copysignf", ret = "float", params = ["float", "float"], variadic = false, custom = false),
    (name = "__builtin_copysignl", ret = "long double", params = ["long double", "long double"], variadic = false, custom = false),
    (name = "__builtin_bswap16", ret = "unsigned short", params = ["unsigned short"], variadic = false, custom = false),
    (name = "__builtin_bswap32", ret = "unsigned int", params = ["unsigned int"], variadic = false, custom = false),
    (name = "__builtin_bswap64", ret = "uint64", params = ["uint64"], variadic = false, custom = false),
    (name = "__builtin_ffs", ret = "int", params = ["int"], variadic = false, custom = false),
    (name = "__builtin_clrsb", ret = "int", params = ["int"], variadic = false, custom = false),
    (name = "__builtin_ctz", ret = "int", params = ["unsigned int"], variadic = false, custom = false),
    (name = "__builtin_clz", ret = "int", params = ["unsigned int"], variadic = false, custom = false),
    (name = "__builtin_popcount", ret = "int", params = ["unsigned int"], variadic = false, custom = false),
    (name = "__builtin_parity", ret = "int", params = ["unsigned int"], variadic = false, custom = false),
    (name = "__builtin_ffsl", ret = "int", params = ["long"], variadic = false, custom = false),
    (name = "__builtin_clrsbl", ret = "int", params = ["long"], variadic = false, custom = false),
    (name = "__builtin_ctzl", ret = "int", params = ["unsigned long"], variadic = false, custom = false),
    (name = "__builtin_clzl", ret = "int", params = ["unsigned long"], variadic = false, custom = false),
    (name = "__builtin_popcountl", ret = "int", params = ["unsigned long"], variadic = false, custom = false),
    (name = "__builtin_parityl", ret = "int", params = ["unsigned long"], variadic = false, custom = false),
    (name = "__builtin_ffsll", ret = "int", params = ["long long"], variadic = false, custom = false),
    (name = "__builtin_clrsbll", ret = "int", params = ["long long"], variadic = false, custom = false),
    (name = "__builtin_ctzll", ret = "int", params = ["unsigned long long"], variadic = false, custom = false),
    (name = "__builtin_clzll", ret = "int", params = ["unsigned long long"], variadic = false, custom = false),
    (name = "__builtin_popcountll", ret = "int", params = ["unsigned long long"], variadic = false, custom = false),
    (name = "__builtin_parityll", ret = "int", params = ["unsigned long long"], variadic = false, custom = false),
    (name = "__builtin_signbit", ret = "int", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_signbitf", ret = "int", params = ["float"], variadic = false, custom = false),
    (name = "__builtin_signbitl", ret = "int", params = ["long double"], variadic = false, custom = false),
    (name = "__builtin_isinf", ret = "int", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_isfinite", ret = "int", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_isnan", ret = "int", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_isnormal", ret = "int", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_inf", ret = "double", params = array<string>(), variadic = false, custom = false),
    (name = "__builtin_inff", ret = "float", params = array<string>(), variadic = false, custom = false),
    (name = "__builtin_infl", ret = "long double", params = array<string>(), variadic = false, custom = false),
    (name = "__builtin_huge_val", ret = "double", params = array<string>(), variadic = false, custom = false),
    (name = "__builtin_huge_valf", ret = "float", params = array<string>(), variadic = false, custom = false),
    (name = "__builtin_huge_vall", ret = "long double", params = array<string>(), variadic = false, custom = false),
    (name = "__builtin_fabs", ret = "double", params = ["double"], variadic = false, custom = false),
    (name = "__builtin_fabsf", ret = "float", params = ["float"], variadic = false, custom = false),
    (name = "__builtin_fabsl", ret = "long double", params = ["long double"], variadic = false, custom = false),
    (name = "__builtin_add_overflow", ret = "_Bool", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_sub_overflow", ret = "_Bool", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_mul_overflow", ret = "_Bool", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_isgreater", ret = "int", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_isgreaterequal", ret = "int", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_isless", ret = "int", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_islessequal", ret = "int", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_islessgreater", ret = "int", params = array<string>(), variadic = false, custom = true),
    (name = "__builtin_isunordered", ret = "int", params = array<string>(), variadic = false, custom = true)
]

//! The state of a unit's expressions is the type builder's (`CTypes`): its types, the identifiers
//! in scope and the return type of the function being read.
typedef CIr = CTypes

//! The builtin whose call is the integer literal of clang's answer (`c_consts.das`), its argument
//! never evaluated.
let CONSTANT_P = "__builtin_constant_p"

// the kind of pool type `t`
def private kind_of(r : CIr; t : int) : string => r.pool[t].k

def private is_int(r : CIr; t : int) : bool => r.pool[t].k == "int" || r.pool[t].k == "enum"

def private is_float(r : CIr; t : int) : bool => r.pool[t].k == "float"

def private is_arith(r : CIr; t : int) : bool => is_int(r, t) || is_float(r, t)

def private is_ptr(r : CIr; t : int) : bool => r.pool[t].k == "ptr"

def private is_bool(r : CIr; t : int) : bool => r.pool[t].k == "int" && r.pool[t].spell == "_Bool"

def private unq(r : CIr; t : int) : int => r.unqualified[t]

// pool type `t` without its qualifiers, as clang's `getUnqualifiedType` keeps msvc's `va_list` named,
// in a type that holds it too (`ARCHITECTURE_TYPES_SUGAR.md` section 134); any other type its
// canonical type
def private unq_value(r : CIr; t : int) : int {
    return unq(r, t) if (!c_va_named(r, t) && !c_va_held(r, t))
    var w = t
    while (r.quals[w] != 0) {
        w = r.written[w]
    }
    return w
}

// whether an object of pool type `t` is volatile-qualified, as clang's type says: its own
// qualifiers, or an array's element's
def private is_volatile(r : CIr; t : int) : bool {
    return true if ((r.quals[t] & C_VOLATILE) != 0)
    let u = r.unqualified[t]
    return r.pool[u].k == "array" && is_volatile(r, r.pool[u].elem)
}

// whether pool type `t` is a pointer to unqualified `void`
def private is_void_ptr(r : CIr; t : int) : bool => is_ptr(r, t) && r.pool[r.pool[t].to].k == "void" && r.quals[r.pool[t].to] == 0

// whether pool type `t` points at `void`, qualified or not
def private points_at_void(r : CIr; t : int) : bool => is_ptr(r, t) && r.pool[r.pool[t].to].k == "void"

//! Pool type `t` with no qualifier at any pointer or array level, a function type kept whole: two
//! types with one such form differ in qualifiers at most, as clang's similar types do.
def c_bare(var r : CIr; t : int) : int {
    let u = unq(r, t)
    let k = r.pool[u].k
    if (k == "ptr") {
        let to = c_bare(r, r.pool[u].to)
        return c_pointer(r, to)
    } elif (k == "array") {
        let count = r.pool[u].count
        let elem = c_bare(r, r.pool[u].elem)
        return c_array(r, elem, count)
    }
    return u
}

// pool type `t` without its own qualifiers, an array's taken from its element too (clang's
// `getUnqualifiedType`)
def private unqualified_object(var r : CIr; t : int) : int {
    let u = unq(r, t)
    return u if (r.pool[u].k != "array")
    let count = r.pool[u].count
    let elem = unqualified_object(r, r.pool[u].elem)
    return c_array(r, elem, count)
}

// a new implicit or explicit cast of `kind` to pool type `t` over `x`
def private cast_node(var x : CirExpr?; t : int; kind : string; is_explicit : bool = false) : CirExpr? =>
    new CirExpr(e = "cast", t = t, cast_kind = kind, explicit_cast = is_explicit, a = x)

// whether cast `x` converts a C library function's result to the result its redeclaration
// declares (`finished_call`): its call is typed by the library's result, not its callee's, and
// clang never sees the cast, so no implicit conversion after it merges into it
def private library_conversion(r : CIr; x : CirExpr?) : bool {
    let call = x.a
    return false if (call == null || call.e != "call" || call.fn == null)
    let callee = unq(r, call.fn.t)
    return false if (r.pool[callee].k != "ptr" || r.pool[unq(r, r.pool[callee].to)].k != "func")
    let declared = unq(r, r.pool[unq(r, r.pool[callee].to)].ret)
    return r.pool[declared].k == "int" && declared != unq(r, call.t)
}

//! `x` converted to pool type `t` by an implicit cast of `kind`, as clang's `ImpCastExprToType`:
//! none when `x` has that type already, the cast `x` is retyped when it is an implicit one of the
//! same kind (a promotion and the conversion after it are one cast), the conversion of a C library
//! function's result aside.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-casts")]
def c_implicit(r : CIr; var x : CirExpr?; t : int; kind : string) : CirExpr? {
    return x if (c_same_type(r, x.t, t))
    if (x.e == "cast" && !x.explicit_cast && x.cast_kind == kind && !library_conversion(r, x)) {
        x.t = t
        return x
    }
    return cast_node(x, t, kind)
}

// whether node `x`, of no function type, designates an object: a variable, a string literal, a
// compound literal, a subscript, a member (of a call's record result too, which clang
// materializes), a dereference
def private is_lvalue(x : CirExpr?) : bool => x.e == "ref" || x.e == "index" || x.e == "str_lit" || x.e == "member" || x.e == "compound_lit" || (x.e == "un" && x.op == "deref")

//! The refusal `placed_compound_literal` holds for the compound literal lvalue `x` names
//! (`compound_literal_root`), given as the first error: its address escapes under `&` or an
//! array's decay; a literal read only as a value, or in an operand no run evaluates, is no object
//! whose address anything observes.
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def c_literal_escapes(var r : CIr; x : CirExpr?) {
    let root = r.unevaluated > 0 ? 0ul : compound_literal_root(x)
    return if (root == 0ul)
    get(r.literal_refusals, root) $(held) {
        c_refuse_where(r, held.place, held.what)
    }
}

//! `x` as a value (C11 6.3.2.1): a function decays to a pointer to it, an array lvalue to a
//! pointer to its first element, any other lvalue is read (`LValueToRValue`, its type unqualified);
//! a decay that is a subscript's or an arrow's base (`indexed`) lets no literal's address escape.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-casts")]
def c_rvalue(var r : CIr; var x : CirExpr?; indexed : bool = false) : CirExpr? {
    let k = kind_of(r, x.t)
    if (k == "func") {
        return cast_node(x, c_pointer(r, x.t), "FunctionToPointerDecay")
    } elif (k == "array") {
        if (!indexed) {
            c_literal_escapes(r, x)
        }
        return cast_node(x, c_pointer(r, r.pool[x.t].elem), "ArrayToPointerDecay")
    } elif (is_lvalue(x)) {
        var read = folded_read(r, x)
        return cast_node(x, unq_value(r, x.t), "LValueToRValue") if (read == null)
        c_take_marks(read, x)
        delete_expr(x)
        return read
    }
    return x
}

// the fold a direct read of lvalue `x` is, null for none: `x` names an automatic `const` scalar
// whose storage holds its initializer's run-time value and whose direct reads clang's -O0 build
// writes as its fold (`CTypes.read_folds`, `c_reads_fold`); an address or a read through a pointer
// reads its storage
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-fold-floats")]
def private folded_read(r : CIr; x : CirExpr?) : CirExpr? {
    return null if (x.e != "ref" || empty(r.read_folds))
    var at = -1
    get(r.ref_folds, intptr(x)) $(known) {
        at = known.name == x.name && key_exists(r.read_folds, known.at) ? known.at : -1
    }
    return null if (at < 0)
    let u = unq_value(r, x.t)
    if (is_float(r, u)) {
        return c_float_node(r, r.const_folds[at], u)
    }
    let v = r.read_folds?[at] ?? 0l
    return new CirExpr(e = "int_lit", t = u, v = int_lit_text(v, int(c_size_of(r, u)) * 8, r.pool[unq(r, u)].is_signed))
}

//! Folded value `f` clamped to the range of integer pool type `t` into `v`, as clang clamps a
//! conversion of a floating constant that range does not hold; false for a NaN and a value it holds.
def c_float_clamped(r : CIr; f : CFloatValue; t : int; var v : int64&) : bool {
    return false if (f.nan)
    let u = unq(r, t)
    let w = r.pool[u].w
    let signed = r.pool[u].is_signed
    let top = c_float_of_int(signed ? int64((1ul << uint64(w - 1)) - 1ul) : w >= 64 ? -1l : int64((1ul << uint64(w)) - 1ul), !signed)
    let bottom = c_float_of_int(signed ? int64(0ul - (1ul << uint64(w - 1))) : 0l, false)
    if (c_float_compared(f, top) > 0) {
        v = signed ? int64((1ul << uint64(w - 1)) - 1ul) : w >= 64 ? -1l : int64((1ul << uint64(w)) - 1ul)
    } elif (c_float_compared(f, bottom) < 0) {
        v = signed ? int64(0ul - (1ul << uint64(w - 1))) : 0l
    } else {
        return false
    }
    return true
}

//! Literal `lit` that replaces node `x` takes `x`'s macro fields, as Dumper A marks a folded node
//! (`ARCHITECTURE_MACROS.md#c-macros-folds`).
[arch(at="ARCHITECTURE_MACROS.md#c-macros-folds")]
def c_take_marks(var lit : CirExpr?; var x : CirExpr?) {
    lit.macro = x.macro
    lit.fn_macro <- x.fn_macro
    lit.macro_args <- x.macro_args
}

//! The C-IR node of folded value `f` of pool type `t`: one literal, as `docs/c-ir-spec.md` spells a
//! floating value clang folds - `-` before a negative one, `inf`, `nan(0x0)` (which `used` replaces,
//! `c_nan_values_built`).
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-special-values")]
def c_float_node(r : CIr; f : CFloatValue; t : int) : CirExpr? {
    let u = unq(r, t)
    let text = c_float_text(f, c_float_kind(r, u))
    return new CirExpr(e = "float_lit", t = u, v = text.neg ? "-{text.text}" : text.text)
}

// the pool type `int`
def private int_t(var r : CIr) : int => c_builtin(r, "int")

// the width of the bit-field `v` designates or reads, -1 for any other value: a member that is one,
// its read, and as clang's `getSourceBitField` sees through them an assignment's left operand, a
// comma's right one and a prefix `++` or `--` operand
[arch(at="ARCHITECTURE_RECORDS.md#c-records-access")]
def private bitfield_width(r : CIr; v : CirExpr?) : int {
    let m = v.e == "cast" && v.cast_kind == "LValueToRValue" ? v.a : v
    return -1 if (m == null)
    if (m.e == "assign") {
        return bitfield_width(r, m.a)
    } elif (m.e == "comma") {
        return bitfield_width(r, m.b)
    } elif (m.e == "un" && (m.op == "preinc" || m.op == "predec")) {
        return bitfield_width(r, m.a)
    }
    return -1 if (m.e != "member")
    let base_t = m.arrow ? r.pool[unq(r, m.base.t)].to : m.base.t
    let rec = unq(r, base_t)
    return r.pool[rec].fields[m.field].is_bitfield ? r.pool[rec].fields[m.field].bit_w : -1
}

//! `x` as a value under clang's usual unary conversions: the integer promotions (C11 6.3.1.1p2), an
//! integer narrower than `int` `int`; a floating value narrower than the evaluation type `#pragma clang fp
//! eval_method` puts in force (`r.fp`) widened to it, `double` or `long double`.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-operands")]
def c_promote(var r : CIr; var x : CirExpr?) : CirExpr? {
    var v = c_rvalue(r, x)
    let t = unq(r, v.t)
    if (is_float(r, t) && (r.fp.eval_method == PpFpEval.as_double || r.fp.eval_method == PpFpEval.extended)) {
        let wide = r.fp.eval_method == PpFpEval.extended ? "long double" : "double"
        let narrower = r.pool[t].spell != "long double" && (wide == "long double" || r.pool[t].w < 64)
        return narrower ? c_implicit(r, v, c_builtin(r, wide), "FloatingCast") : v
    }
    let to = promoted(r, v, t)
    return c_same_type(r, to, v.t) ? v : c_implicit(r, v, to, "IntegralCast")
}

// the type value or lvalue `x` of unqualified pool type `t` takes under the integer promotions: a
// bit-field narrower than `int` is `int` whatever its type's width, one as wide as `int` is `int`
// or, of an unsigned type, `unsigned int`, a wider one keeps its type; an enum is its integer
// type, an integer narrower than `int` is `int`; any other type its own
[arch(at="ARCHITECTURE_RECORDS.md#c-records-access")]
def private promoted(var r : CIr; x : CirExpr?; t : int) : int {
    let width = bitfield_width(r, x)
    let underlying = r.pool[t].k == "enum" ? c_builtin(r, r.pool[t].is_signed ? "int" : "unsigned int") : t
    if (width >= 0 && width <= r.tu.target.int_w) {
        return width < r.tu.target.int_w || r.pool[underlying].is_signed ? int_t(r) : c_builtin(r, "unsigned int")
    } elif (is_int(r, underlying) && r.pool[underlying].w < r.tu.target.int_w) {
        return int_t(r)
    }
    return underlying
}

// the rank of integer pool type `t` (C11 6.3.1.1p1) by its spelling
def private rank(r : CIr; t : int) : int {
    let spell = r.pool[t].spell
    let base = starts_with(spell, "unsigned ") ? slice(spell, length("unsigned ")) : spell
    return base == "long long" ? 5 : base == "long" ? 4 : base == "int" ? 3 : base == "short" ? 2 : base == "_Bool" ? 0 : 1
}

// the unsigned type of the rank of signed integer pool type `t`
def private unsigned_of(var r : CIr; t : int) : int => c_builtin(r, "unsigned {r.pool[t].spell}")

// the castKind of an arithmetic conversion from pool type `from` to `to`
def private arith_kind(r : CIr; from, to : int) : string {
    if (is_bool(r, to)) {
        return is_float(r, from) ? "FloatingToBoolean" : "IntegralToBoolean"
    } elif (is_int(r, from)) {
        return is_int(r, to) ? "IntegralCast" : "IntegralToFloating"
    }
    return is_int(r, to) ? "FloatingToIntegral" : "FloatingCast"
}

// the common real type of promoted arithmetic pool types `a` and `b` (C11 6.3.1.8)
def private common_type(var r : CIr; a, b : int) : int {
    return a if (a == b)
    if (is_float(r, a) || is_float(r, b)) {
        let wa = is_float(r, a) ? (r.pool[a].spell == "long double" ? 3 : r.pool[a].w == 64 ? 2 : 1) : 0
        let wb = is_float(r, b) ? (r.pool[b].spell == "long double" ? 3 : r.pool[b].w == 64 ? 2 : 1) : 0
        return wa >= wb ? a : b
    }
    let sa = r.pool[a].is_signed
    let sb = r.pool[b].is_signed
    if (sa == sb) {
        return rank(r, a) >= rank(r, b) ? a : b
    }
    let u = sa ? b : a
    let s = sa ? a : b
    if (rank(r, u) >= rank(r, s)) {
        return u
    } elif (r.pool[s].w > r.pool[u].w) {
        return s
    }
    return unsigned_of(r, s)
}

//! The usual arithmetic conversions of `a` and `b` (C11 6.3.1.8): each promoted, then the one of
//! the other type converted to the common type; the common type returned.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-operands")]
def c_arith(var r : CIr; var a, b : CirExpr?&) : int {
    a = c_promote(r, a)
    b = c_promote(r, b)
    let common = common_type(r, a.t, b.t)
    a = c_implicit(r, a, common, arith_kind(r, a.t, common))
    b = c_implicit(r, b, common, arith_kind(r, b.t, common))
    return common
}

//! Value `v` converted to integer pool type `t` (C11 6.3.1.3: wrapped to its width, sign-extended
//! when signed); unchanged for any other type.
def c_converted(r : CIr; t : int; v : int64) : int64 => held_in(r, t, v)

// the value `v` held in integer pool type `t`: wrapped to its width, sign-extended when signed
def private held_in(r : CIr; t : int; v : int64) : int64 {
    let w = r.pool[t].w
    return v if (!is_int(r, t) || w >= 64)
    let low = v & ((1l << int64(w)) - 1l)
    return r.pool[t].is_signed && (low >> int64(w - 1)) != 0l ? low - (1l << int64(w)) : low
}

//! Whether C-IR call `x` is `__builtin_expect(v, e)`, whose value is `v`.
def c_is_expect(x : CirExpr?) : bool => x.e == "call" && x.fn != null && x.fn.e == "cast" && x.fn.a != null && x.fn.a.e == "ref" && x.fn.a.name == "__builtin_expect" && length(x.args) == 2

//! The value of C-IR `int_lit` text `text`, its decimal digits after an optional minus sign
//! (`int_lit_text`), its bits as `int64`.
def c_int_lit_value(text : string) : int64 {
    let negative = starts_with(text, "-")
    var u = 0ul
    for (ch in negative ? slice(text, 1) : text) {
        u = u * 10ul + uint64(ch - '0')
    }
    return negative ? -int64(u) : int64(u)
}

//! The value of integer constant expression `x` (C11 6.6) into `v`: literals, integer casts, the
//! unary, binary, logical and conditional operators, `sizeof`, `__builtin_expect`; false for any other node.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-constants")]
def c_fold(r : CIr; x : CirExpr?; var v : int64&) : bool {
    return false if (x == null || !is_int(r, x.t))
    if (x.e == "int_lit") {
        v = held_in(r, x.t, c_int_lit_value(x.v))
        return true
    } elif (x.e == "sizeof_v" || x.e == "alignof_v" || x.e == "offsetof") {
        v = int64(x.trait_v)
        return true
    } elif (x.e == "enum_ref") {
        v = held_in(r, x.t, int64(x.trait_v))
        return true
    } elif (x.e == "cast") {
        return fold_cast(r, x, v)
    } elif ((x.e == "un" && x.op == "not" && x.a != null && is_float(r, x.a.t)) || (x.e == "cond" && x.c != null && is_float(r, x.c.t))) {
        return floating_operand(r, x, v)
    } elif (x.e == "un") {
        return fold_unary(r, x, v)
    } elif (x.e == "cond") {
        var c = 0l
        return false if (!truth_value(r, x.c, c))
        return c_fold(r, c != 0l ? x.a : x.b, v)
    } elif (x.e == "call") {
        // `__builtin_expect(v, e)` is `v`; clang's evaluator never evaluates `e`
        return c_is_expect(x) && c_fold(r, x.args[0], v)
    }
    return fold_operation(r, x, v)
}

// the value of binary operator node `x` into `v`, and of a `const` object's reference, a member or
// element read of a `const` aggregate, a read through a pointer and a comma where an array size is
// folded as GNU's extension folds it (`CTypes.folds_consts`)
def private fold_operation(r : CIr; x : CirExpr?; var v : int64&) : bool {
    var f : CFloatValue
    if (x.e == "bin") {
        return fold_bin(r, x, v)
    } elif (!r.folds_consts) {
        return false
    } elif (x.e == "ref") {
        return const_read(r, x, f) && c_float_truncated(f, !r.pool[unq(r, x.t)].is_signed, v)
    } elif (x.e == "member" || x.e == "index" || (x.e == "un" && x.op == "deref")) {
        return aggregate_read(r, x, f) && c_float_truncated(f, !r.pool[unq(r, x.t)].is_signed, v)
    }
    return x.e == "comma" && discarded_folds(r, x.a) && c_fold(r, x.b, v)
}

// the value of unary operator node `x` into `v`; `!` reads a pointer operand's truth, a dereference
// is a read through a pointer
def private fold_unary(r : CIr; x : CirExpr?; var v : int64&) : bool {
    return fold_operation(r, x, v) if (x.op == "deref")
    var a = 0l
    return false if (!(x.op == "not" ? truth_value(r, x.a, a) : c_fold(r, x.a, a)))
    v = held_in(r, x.t, x.op == "neg" ? -a : x.op == "bnot" ? ~a : x.op == "not" ? (a == 0l ? 1l : 0l) : a)
    return x.op == "neg" || x.op == "bnot" || x.op == "not" || x.op == "plus"
}

// the truth of scalar `x` into `v`, nonzero for true: an integer's value, a floating fold's being
// nonzero, a pointer's not being null as GNU's extension folds it
def private truth_value(r : CIr; x : CirExpr?; var v : int64&) : bool {
    if (x != null && is_float(r, x.t)) {
        var f : CFloatValue
        return false if (!c_fold_float(r, x, f))
        v = c_float_nonzero(f) ? 1l : 0l
        return true
    }
    return c_fold(r, x, v) if (x == null || !is_ptr(r, x.t))
    return false if (!r.folds_consts)
    let p <- pointer_value(r, x, r.folds_automatic)
    v = p.state == 0 || p.offset != 0l ? 1l : 0l
    return p.state >= 0
}

// the `CConstInit` of the `const` aggregate or pointer reference `x` names, -1 for none
def private init_of(r : CIr; x : CirExpr?) : int {
    var at = -1
    get(r.ref_inits, intptr(x)) $(known) {
        at = known.name == x.name ? known.at : -1
    }
    return at
}

// the object and the path of positions (`CConstInit`) member or element read `x` names in a
// `const` aggregate, the object -1 where clang's evaluator reads none: an inactive union member, an
// element out of the array's bounds, a read through a pointer
def private item_path(r : CIr; x : CirExpr?) : tuple<at : int; path : string> {
    if (x == null) {
        return (at = -1, path = "")
    } elif (x.e == "ref") {
        return (at = init_of(r, x), path = "")
    } elif (x.e == "cast" && x.cast_kind == "ArrayToPointerDecay") {
        return item_path(r, x.a)
    } elif (x.e == "member" && !x.arrow && x.base != null) {
        let outer = item_path(r, x.base)
        return outer if (outer.at < 0)
        if (kind_of(r, unq(r, x.base.t)) == "union") {
            // clang's evaluator reads only the union's initialized member, the first one for none
            let active = r.const_inits[outer.at].unions?[outer.path] ?? 0
            return (at = -1, path = "") if (active != x.field)
        }
        return (at = outer.at, path = "{outer.path}/{x.field}")
    } elif (x.e == "index" && x.base != null && x.i != null) {
        let arr = is_ptr(r, x.base.t) ? x.base : x.i
        let i = is_ptr(r, x.base.t) ? x.i : x.base
        var n = 0l
        return (at = -1, path = "") if (arr.e != "cast" || arr.cast_kind != "ArrayToPointerDecay" || !c_fold(r, i, n))
        let count = r.pool[unq(r, arr.a.t)].count
        return (at = -1, path = "") if (n < 0l || n >= int64(count))
        let outer = item_path(r, arr.a)
        return outer.at < 0 ? outer : (at = outer.at, path = "{outer.path}/{n}")
    }
    return (at = -1, path = "")
}

// the value of scalar member or element read `x` of a `const` aggregate into `v` (`CConstInit`)
def private item_read(r : CIr; x : CirExpr?; var v : CFloatValue&) : bool => leaf_read(r, item_path(r, x), v)

// the value of scalar member or element read `x` of a `const` aggregate into `v`, directly or through
// a pointer into it (`CConstInit`); none for a volatile read, which clang's evaluator never folds:
// `x.vol` is its type's, which holds the qualifiers of every member and element step above it
def private aggregate_read(r : CIr; x : CirExpr?; var v : CFloatValue&) : bool {
    return false if (x == null || x.vol)
    return item_read(r, x, v) || (through_pointer(x) && active_through(r, x) && read_through(r, object_address(r, x, r.folds_automatic), x.t, v))
}

// whether item `item` of a `const` aggregate, or an item holding it, does not fold
def private item_opaque(r : CIr; item : tuple<at : int; path : string>) : bool {
    var prefix = ""
    for (part in split(item.path, "/")) {
        prefix = empty(part) ? prefix : "{prefix}/{part}"
        return true if (key_exists(r.const_inits[item.at].opaque, prefix))
    }
    return false
}

// the value of scalar item `item` of a `const` aggregate into `v`, 0 for one its initializer leaves out
def private leaf_read(r : CIr; item : tuple<at : int; path : string>; var v : CFloatValue&) : bool {
    return false if (item.at < 0 || item_opaque(r, item))
    var read = false
    get(r.const_inits[item.at].leaves, item.path) $(known) {
        read = settled(v, clone_to_move(known))
    }
    return read || settled(v, c_float_of_int(0l, false))
}

//! What clang's evaluator reads of `const` aggregate or pointer initializer `x` of pool type `t`
//! (`CConstInit`).
def c_const_init(r : CIr; t : int; x : CirExpr?) : CConstInit {
    var ci = CConstInit()
    if (kind_of(r, unq(r, t)) == "ptr") {
        ci.ptr <- pointer_value(r, x)
        ci.discards = discarded_folds(r, x)
    } else {
        const_items(r, ci, "", t, x)
    }
    return <- ci
}

// the items of initializer `x` of pool type `t` at path `path` into `ci`
def private const_items(r : CIr; var ci : CConstInit; path : string; t : int; x : CirExpr?) {
    let u = unq(r, t)
    let k = kind_of(r, u)
    var i = 0l
    var f : CFloatValue
    if (x == null) {
        ci.opaque |> insert(path)
    } elif (x.e == "init_list" && (k == "struct" || k == "union" || k == "array")) {
        if (k == "union" && length(x.init_items) == 1) {
            ci.unions[path] = x.init_items[0].pos
        }
        for (item in x.init_items) {
            let ft = k == "array" ? r.pool[u].elem : r.pool[u].fields[item.pos].t
            const_items(r, ci, "{path}/{item.pos}", ft, item.v)
        }
    } elif (x.e == "init_list" && length(x.init_items) == 1) {
        // a braced scalar
        const_items(r, ci, path, t, x.init_items[0].v)
    } elif (x.e == "init_list" && empty(x.init_items)) {
        return
    } elif (x.e == "str_lit" && k == "array") {
        let e = unq(r, r.pool[u].elem)
        for (b, n in x.bytes, count()) {
            break if (n >= r.pool[u].count)
            let value = r.pool[e].is_signed && int64(b) >= 128l ? int64(b) - 256l : int64(b)
            ci.leaves["{path}/{n}"] <- c_float_of_int(value, false)
        }
    } elif (k == "ptr") {
        ci.pointers[path] <- pointer_value(r, x)
    } elif (is_int(r, u) && c_fold(r, x, i)) {
        ci.leaves[path] <- c_float_of_int(i, !r.pool[u].is_signed)
    } elif (is_float(r, u) && c_fold_float(r, x, f)) {
        ci.leaves[path] <- f
    } else {
        ci.opaque |> insert(path)
    }
}

// the value of pointer expression `x` as GNU's extension folds it (`CPointerValue`), an automatic
// or thread-local object's address a value for `frame`: a condition's, which clang's evaluator
// folds in the function's own frame
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-pointer-values")]
def private pointer_value(r : CIr; x : CirExpr?; frame : bool = false) : CPointerValue {
    var n = 0l
    if (x == null) {
        return <- CPointerValue()
    } elif (x.e == "cast" && x.a != null && is_int(r, x.a.t)) {
        // an integer's pointer has no object: its integer value is its offset
        return <- CPointerValue(state = c_fold(r, x.a, n) ? 1 : -1, offset = n)
    } elif (x.e == "cast" && x.cast_kind == "ArrayToPointerDecay") {
        var p <- object_address(r, x.a, frame)
        narrow(r, p, x.a.t)
        return <- p
    } elif ((x.e == "cast" && x.cast_kind == "FunctionToPointerDecay") || (x.e == "un" && x.op == "addr")) {
        return <- object_address(r, x.a, frame)
    } elif (x.e == "cast" && x.cast_kind == "LValueToRValue") {
        return <- stored_pointer(r, x.a)
    } elif (x.e == "cast") {
        var p <- pointer_value(r, x.a, frame)
        // a cast between pointers that changes more than qualifiers reinterprets the pointee
        p.invalid = p.invalid || x.cast_kind == "BitCast"
        return <- p
    } elif (x.e == "bin" && (x.op == "add" || x.op == "sub") && x.a != null && x.b != null) {
        let left = is_ptr(r, x.a.t)
        var p <- pointer_value(r, left ? x.a : x.b, frame)
        advance(r, p, x.t, left ? x.b : x.a, x.op == "sub")
        return <- p
    }
    return <- CPointerValue()
}

// the bytes one element of pool pointer type `t` steps: its pointee's size, 1 for a function or
// `void`, as GNU's extension gives both
def private step_size(r : CIr; t : int) : int64 {
    let to = r.pool[unq(r, t)].to
    let k = r.pool[unq(r, to)].k
    return k == "func" || k == "void" ? 1l : c_type_size(r, to)
}

// the bytes of object type `t` an order compares offsets within: a function has none, so clang's
// evaluator orders only its address itself
def private order_extent(r : CIr; t : int) : int64 => r.pool[unq(r, t)].k == "func" ? 0l : c_type_size(r, t)

// pointer value `p` of pool pointer type `t` moved by integer expression `i` elements, back for
// `back`; a value the evaluator does not fold where `p` is not into an object or `i` does not fold,
// one it reads nothing through once it leaves the subobject it steps in, one past its end aside
def private advance(r : CIr; var p : CPointerValue&; t : int; i : CirExpr?; back : bool) {
    var n = 0l
    let size = step_size(r, t)
    if (p.state < 0 || size <= 0l || !c_fold(r, i, n)) {
        p.state = -1
        return
    }
    p.offset += (back ? -n : n) * size
    p.invalid = p.invalid || p.offset < p.lo || p.offset > p.hi
}

// pointer value `p` stepped into the subobject of pool type `t` at its offset, as clang's designator
// steps into a member or an array's elements: its arithmetic then steps in that subobject, and one
// entered from one past the end of the subobject `p` stepped in reads nothing
def private narrow(r : CIr; var p : CPointerValue&; t : int) {
    p.invalid = p.invalid || p.offset >= p.hi
    p.lo = p.offset
    p.hi = p.offset + c_type_size(r, t)
}

// the address of lvalue `x` as GNU's extension folds it: an object of static storage, an automatic
// or thread-local one for `frame` (`pointer_value`), a function, a string literal, an element or
// member of one, what a pointer it dereferences points to
def private object_address(r : CIr; x : CirExpr?; frame : bool = false) : CPointerValue {
    if (x == null) {
        return <- CPointerValue()
    } elif (x.e == "ref") {
        return <- CPointerValue() if (!frame && (r.no_address_refs?[intptr(x)] ?? true))
        var fold_at = -1
        get(r.ref_folds, intptr(x)) $(known) {
            fold_at = known.name == x.name ? known.at : -1
        }
        return <- CPointerValue(state = 0, base = x.name, t = x.t, at = int2(fold_at, init_of(r, x)), hi = c_type_size(r, x.t))
    } elif (x.e == "str_lit") {
        var p = CPointerValue(state = 0, base = "\"{intptr(x)}", t = x.t, hi = c_type_size(r, x.t))
        p.bytes := x.bytes
        return <- p
    } elif (x.e == "index" && x.base != null && x.i != null) {
        let left = is_ptr(r, x.base.t)
        var p <- pointer_value(r, left ? x.base : x.i, frame)
        advance(r, p, left ? x.base.t : x.i.t, left ? x.i : x.base, false)
        return <- p
    } elif (x.e == "member" && x.base != null) {
        var p <- x.arrow ? pointer_value(r, x.base, frame) : object_address(r, x.base, frame)
        let off = field_offset(r, unq(r, x.arrow ? r.pool[unq(r, x.base.t)].to : x.base.t), x.field)
        p.state = off < 0l ? -1 : p.state
        p.offset += off
        narrow(r, p, x.t)
        return <- p
    } elif (x.e == "un" && x.op == "deref") {
        var p <- pointer_value(r, x.a, frame)
        // clang's evaluator dereferences no pointer without an object
        p.state = p.state == 1 ? -1 : p.state
        return <- p
    }
    return <- CPointerValue()
}

// the value a read of pointer object `x` gives: a `const` pointer's, or a pointer item's of a
// `const` aggregate (a null pointer for an item its initializer leaves out)
def private stored_pointer(r : CIr; x : CirExpr?) : CPointerValue {
    if (x != null && x.e == "ref") {
        let at = init_of(r, x)
        return <- at >= 0 ? clone_to_move(r.const_inits[at].ptr) : CPointerValue()
    }
    let item = item_path(r, x)
    return <- CPointerValue() if (item.at < 0 || item_opaque(r, item))
    var p = CPointerValue(state = 1)
    get(r.const_inits[item.at].pointers, item.path) $(known) {
        p := known
    }
    return <- p
}

// the byte offset of field `field` in record pool type `rec` as its layout places it, -1 for a
// record without one or a bit-field
def private field_offset(r : CIr; rec : int; field : int) : int64 {
    var bits = -1l
    get(r.layouts, rec) $(l) {
        bits = r.pool[rec].fields[field].is_bitfield ? -1l : l.offsets[field]
    }
    return bits < 0l ? -1l : bits / 8l
}

// the field of record pool type `rec` holding byte `off`, the union's initialized member for a
// union, -1 for none (`CConstInit.unions` at `path` of initializer `at`)
def private field_at(r : CIr; rec : int; off : int64; at : int; path : string) : int {
    if (kind_of(r, rec) == "union") {
        let active = r.const_inits[at].unions?[path] ?? 0
        return off < c_type_size(r, r.pool[rec].fields[active].t) ? active : -1
    }
    for (f, i in r.pool[rec].fields, count()) {
        let start = field_offset(r, rec, i)
        return i if (start >= 0l && off >= start && off < start + c_type_size(r, f.t))
    }
    return -1
}

// the value of a read of pool type `rt` through pointer value `p` into `v`: a string literal's
// byte, a `const` scalar object, a scalar item of a `const` aggregate the offset names inside the
// subobject `p` steps in
def private read_through(r : CIr; p : CPointerValue; rt : int; var v : CFloatValue&) : bool {
    let size = c_type_size(r, rt)
    return false if (p.state != 0 || p.invalid || p.offset < p.lo || p.offset + size > p.hi || size <= 0l)
    if (starts_with(p.base, "\"")) {
        return false if (size != 1l || p.offset >= int64(r.pool[unq(r, p.t)].count))
        let b = p.offset < long_length(p.bytes) ? int64(p.bytes[p.offset]) : 0l
        return settled(v, c_float_of_int(r.pool[unq(r, rt)].is_signed && b >= 128l ? b - 256l : b, false))
    }
    let item = item_of(r, p, -1)
    let t = item.t
    return false if (!item.ok || c_type_size(r, t) != size || !(is_int(r, t) || is_float(r, t)))
    return p.at.x >= 0 && settled(v, clone_to_move(r.const_folds[p.at.x])) if (empty(item.path))
    return leaf_read(r, (at = p.at.y, path = item.path), v)
}

// the item of its `const` object pointer value `p` points to the start of: the path of positions
// down to the first item of pool type `stop` there, or to a scalar for -1; not ok for none or for
// one in a volatile member, which clang's evaluator never reads, and for a value into no object
def private item_of(r : CIr; p : CPointerValue; stop : int) : tuple<ok : bool; path : string; t : int> {
    return (ok = false, path = "", t = -1) if (p.state != 0)
    var t = unq(r, p.t)
    var off = p.offset
    var steps : array<int64>
    while (t != stop && (kind_of(r, t) == "array" || ((kind_of(r, t) == "struct" || kind_of(r, t) == "union") && p.at.y >= 0))) {
        if (kind_of(r, t) == "array") {
            let es = c_type_size(r, r.pool[t].elem)
            return (ok = false, path = "", t = -1) if (es <= 0l || off < 0l || off / es >= int64(r.pool[t].count))
            steps |> push(off / es)
            off = off % es
            t = unq(r, r.pool[t].elem)
        } else {
            let f = field_at(r, t, off, p.at.y, path_of(steps))
            return (ok = false, path = "", t = -1) if (f < 0 || is_volatile(r, r.pool[t].fields[f].t))
            steps |> push(int64(f))
            off -= field_offset(r, t, f)
            t = unq(r, r.pool[t].fields[f].t)
        }
    }
    return (ok = off == 0l && (stop < 0 || t == stop), path = path_of(steps), t = t)
}

// the `CConstInit` path of positions `steps`
def private path_of(steps : array<int64>) : string {
    return build_string() $(var w) {
        for (step in steps) {
            w |> write("/")
            w |> write(step)
        }
    }
}

// whether member read `x` through a pointer names its union's initialized member, where clang's
// evaluator reads only that one; true for a member of a struct
def private active_through(r : CIr; x : CirExpr?) : bool {
    return true if (x.e != "member" || x.base == null)
    let record = unq(r, x.arrow ? r.pool[unq(r, x.base.t)].to : x.base.t)
    return true if (kind_of(r, record) != "union")
    let p <- x.arrow ? pointer_value(r, x.base, r.folds_automatic) : object_address(r, x.base, r.folds_automatic)
    let item = item_of(r, p, record)
    return p.state == 0 && item.ok && p.at.y >= 0 && (r.const_inits[p.at.y].unions?[item.path] ?? 0) == x.field
}

// whether lvalue `x` is reached through a pointer: a dereference, an `->`, an index of a pointer or
// of a string literal
def private through_pointer(x : CirExpr?) : bool {
    if (x == null) {
        return false
    } elif ((x.e == "un" && x.op == "deref") || x.e == "str_lit") {
        return true
    } elif (x.e == "member") {
        return x.arrow || through_pointer(x.base)
    } elif (x.e == "index" && x.base != null && x.i != null) {
        let arr = x.base.e == "cast" && x.base.cast_kind == "ArrayToPointerDecay" ? x.base : x.i
        return arr.e != "cast" || arr.cast_kind != "ArrayToPointerDecay" || through_pointer(arr.a)
    }
    return false
}

// whether pointer value `p` is null, into a function, or points into its object rather than one
// past its end, where clang's evaluator compares it for equality with another object's
def private inside(r : CIr; p : CPointerValue) : bool => p.state == 1 || p.offset == 0l || r.pool[unq(r, p.t)].k == "func" || (p.offset > 0l && p.offset < c_type_size(r, p.t))

// the value of comparison or difference node `x` over pointers into `v`, folded as GNU's extension
// folds it: two pointers into one object by their offsets, ordered only while both lie in it or one
// past its end; distinct objects unequal unless one pointer is one past its object's end
def private fold_pointer_bin(r : CIr; x : CirExpr?; var v : int64&) : bool {
    let a <- pointer_value(r, x.a, r.folds_automatic)
    let b <- pointer_value(r, x.b, r.folds_automatic)
    let same = (a.state == 1 && b.state == 1) || (a.state == 0 && b.state == 0 && a.base == b.base)
    return false if (a.state < 0 || b.state < 0)
    if (x.op == "eq" || x.op == "ne") {
        return false if (!same && (!inside(r, a) || !inside(r, b) || (a.state == 1 && a.offset != 0l) || (b.state == 1 && b.offset != 0l)))
        v = (same && a.offset == b.offset) == (x.op == "eq") ? 1l : 0l
        return true
    } elif (x.op == "sub") {
        let size = step_size(r, x.a.t)
        // a difference of no whole elements truncates toward zero, as clang's evaluator divides
        return false if (!same || size <= 0l)
        v = held_in(r, x.t, (a.offset - b.offset) / size)
        return true
    }
    // a null pointer has no object to lie in
    let limit = a.state == 0 ? order_extent(r, a.t) : 0l
    return false if (!same || (a.state == 0 && (a.offset < 0l || a.offset > limit || b.offset < 0l || b.offset > limit)))
    v = x.op == "lt" ? (a.offset < b.offset ? 1l : 0l) : x.op == "gt" ? (a.offset > b.offset ? 1l : 0l) : x.op == "le" ? (a.offset <= b.offset ? 1l : 0l) : (a.offset >= b.offset ? 1l : 0l)
    return true
}

// whether comma left operand `x` is one clang's evaluator evaluates and discards without a side
// effect: a value `c_fold` or `c_fold_float` folds, a string literal, the address of an object of
// static storage, or a comma of such
def private discarded_folds(r : CIr; x : CirExpr?) : bool {
    var left = 0l
    var f : CFloatValue
    if (x == null) {
        return false
    } elif (x.e == "comma") {
        return discarded_folds(r, x.a) && discarded_folds(r, x.b)
    } elif (x.e == "str_lit") {
        return true
    } elif (x.e == "cast" && !x.explicit_cast && !is_int(r, x.t) && !is_float(r, x.t)) {
        return discarded_folds(r, x.a)
    } elif (x.e == "un" && x.op == "addr") {
        return x.a != null && x.a.e == "ref" && !(r.no_address_refs?[intptr(x.a)] ?? true)
    } elif (x.e == "ref" && r.folds_consts && init_of(r, x) >= 0) {
        return r.const_inits[init_of(r, x)].discards
    }
    return c_fold(r, x, left) || c_fold_float(r, x, f)
}

// the value of binary operator node `x` into `v`, folded as clang's evaluator folds it
def private fold_bin(r : CIr; x : CirExpr?; var v : int64&) : bool {
    return fold_floating_bin(r, x, v) if (x.a != null && is_float(r, x.a.t))
    let logical = x.op == "land" || x.op == "lor"
    return fold_pointer_bin(r, x, v) if (r.folds_consts && !logical && x.a != null && x.b != null && is_ptr(r, x.a.t))
    var a, b : int64
    if (logical) {
        return false if (!truth_value(r, x.a, a))
        // the left operand that decides leaves the right one unevaluated
        let decided = (a != 0l) == (x.op == "lor")
        return false if (!decided && !truth_value(r, x.b, b))
        v = decided ? a != 0l ? 1l : 0l : b != 0l ? 1l : 0l
        return true
    }
    return false if (!c_fold(r, x.a, a) || !c_fold(r, x.b, b))
    var op = x.op
    if (op == "shl" || op == "shr") {
        // a negative count shifts the other way; a count past the left operand's width is its width less one
        if (b < 0l && r.pool[x.b.t].is_signed) {
            op = op == "shl" ? "shr" : "shl"
            b = -b
        }
        let top = int64(r.pool[x.a.t].w) - 1l
        b = b < 0l || b > top ? top : b
    }
    return false if (!fold_binary(op, !r.pool[x.a.t].is_signed, a, b, v))
    v = held_in(r, x.t, v)
    return true
}

// the value of integer cast `x` into `v`: of an integer constant expression, or of a floating
// constant cast at once to the integer type (C11 6.6p6), truncated toward zero; to `_Bool` any
// nonzero floating value is 1 (6.3.1.2p1), never its truncation
def private fold_cast(r : CIr; x : CirExpr?; var v : int64&) : bool {
    var inner = 0l
    if (x.a != null && x.a.e == "float_lit" && is_bool(r, x.t)) {
        v = x.a.v != "0x0p+0" && x.a.v != "-0x0p+0" ? 1l : 0l
        return true
    } elif (x.a != null && x.a.e == "float_lit" && c_float_integer(x.a.v, inner)) {
        // a floating constant's value the integer type does not hold is no integer constant (C11 6.3.1.4p1)
        return false if (held_in(r, x.t, inner) != inner)
    } elif (x.a != null && is_float(r, x.a.t)) {
        // clang's evaluator folds a floating operand, the integer type holding its truncated value
        var f : CFloatValue
        return false if (!c_fold_float(r, x.a, f))
        if (is_bool(r, x.t)) {
            v = c_float_nonzero(f) ? 1l : 0l
            return true
        }
        let unsigned = !r.pool[unq(r, x.t)].is_signed
        if (!c_float_truncated(f, unsigned, inner) || held_in(r, x.t, inner) != inner) {
            return r.folds_saturated && c_float_clamped(r, f, x.t, v)
        }
    } elif (x.a != null && is_ptr(r, x.a.t)) {
        // GNU's extension folds a pointer's truth, and the integer value of a pointer with no object:
        // its offset, from null or an integer, held in the integer type
        return false if (!r.folds_consts)
        let p <- pointer_value(r, x.a, r.folds_automatic)
        return false if (p.state < 0 || (p.state == 0 && !is_bool(r, x.t)))
        v = is_bool(r, x.t) ? (p.state == 0 || p.offset != 0l ? 1l : 0l) : held_in(r, x.t, p.offset)
        return true
    } elif (x.a == null || !is_int(r, x.a.t) || !c_fold(r, x.a, inner)) {
        return false
    }
    v = is_bool(r, x.t) ? (inner != 0l ? 1l : 0l) : held_in(r, x.t, inner)
    return true
}

// the value of `!` over a floating operand, or of `?:` with a floating condition, node `x` into `v`
def private floating_operand(r : CIr; x : CirExpr?; var v : int64&) : bool {
    var f : CFloatValue
    return false if (!c_fold_float(r, x.e == "un" ? x.a : x.c, f))
    if (x.e == "un") {
        v = c_float_nonzero(f) ? 0l : 1l
        return true
    }
    return c_fold(r, c_float_nonzero(f) ? x.a : x.b, v)
}

// the value of comparison or logical operator node `x` over floating operands into `v`, folded as
// clang's evaluator folds it: a comparison with a NaN is false but for `!=`
def private fold_floating_bin(r : CIr; x : CirExpr?; var v : int64&) : bool {
    var a : CFloatValue
    return false if (!c_fold_float(r, x.a, a))
    if (x.op == "land" || x.op == "lor") {
        let decided = c_float_nonzero(a) == (x.op == "lor")
        var b : CFloatValue
        var right = 0l
        if (!decided) {
            if (is_float(r, x.b.t)) {
                return false if (!c_fold_float(r, x.b, b))
                right = c_float_nonzero(b) ? 1l : 0l
            } else {
                return false if (!c_fold(r, x.b, right))
            }
        }
        v = decided ? (x.op == "lor" ? 1l : 0l) : right != 0l ? 1l : 0l
        return true
    }
    var b : CFloatValue
    return false if (!c_fold_float(r, x.b, b))
    let c = c_float_compared(a, b)
    let op = x.op
    let truth = (op == "lt" ? c == -1 : op == "gt" ? c == 1 : op == "le" ? c == -1 || c == 0 : op == "ge" ? c == 1 || c == 0
        : op == "eq" ? c == 0 : op == "ne" ? c != 0 : false)
    return false if (op != "lt" && op != "gt" && op != "le" && op != "ge" && op != "eq" && op != "ne")
    v = truth ? 1l : 0l
    return true
}

// the folded value of the `const` object reference `x` names into `v` (`CTypes.ref_folds`); false
// for any other lvalue
def private const_read(r : CIr; x : CirExpr?; var v : CFloatValue&) : bool {
    return false if (x == null || x.e != "ref")
    var read = false
    get(r.ref_folds, intptr(x)) $(known) {
        read = known.name == x.name && settled(v, clone_to_move(r.const_folds[known.at]))
    }
    return read
}

//! The value of scalar lvalue `x` into `v` where it is a compound literal or a member or an element
//! of one (below `.` and a constant index) and an automatic object's initializer is folded
//! (`CTypes.folds_automatic`), as clang's evaluator reads the literal's items (`c_const_init`);
//! false for a union's inactive member, an element out of bounds and an item it does not fold.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-fold-floats")]
def c_literal_read(r : CIr; x : CirExpr?; var v : CFloatValue&) : bool {
    return false if (!r.folds_automatic)
    var path = ""
    var members : array<tuple<at : string; field : int>>
    let root = literal_path(r, x, path, members)
    return false if (root == null || root.init == null)
    let ci <- c_const_init(r, root.t, root.init)
    for (m in members) {
        // clang's evaluator reads only the union's initialized member, the first one for none
        return false if ((ci.unions?[m.at] ?? 0) != m.field)
    }
    var prefix = ""
    for (part in split(path, "/")) {
        prefix = empty(part) ? prefix : "{prefix}/{part}"
        return false if (key_exists(ci.opaque, prefix))
    }
    var read = false
    get(ci.leaves, path) $(known) {
        read = settled(v, clone_to_move(known))
    }
    return read || settled(v, c_float_of_int(0l, false))
}

// the compound literal lvalue `x` is or names a member or element of (`c_literal_read`), null for
// none: the item's path of positions into `path`, each union member's path and field into `members`
def private literal_path(r : CIr; x : CirExpr?; var path : string&; var members : array<tuple<at : string; field : int>>) : CirExpr const? {
    if (x == null) {
        return null
    } elif (x.e == "compound_lit") {
        return x
    } elif (x.e == "cast" && x.cast_kind == "ArrayToPointerDecay") {
        return literal_path(r, x.a, path, members)
    } elif (x.e == "member" && !x.arrow && x.base != null) {
        let root = literal_path(r, x.base, path, members)
        if (root != null && kind_of(r, unq(r, x.base.t)) == "union") {
            members |> push((at = path, field = x.field))
        }
        path = "{path}/{x.field}"
        return root
    } elif (x.e == "index" && x.base != null && x.i != null) {
        let arr = is_ptr(r, x.base.t) ? x.base : x.i
        let i = is_ptr(r, x.base.t) ? x.i : x.base
        var n = 0l
        return null if (arr.e != "cast" || arr.cast_kind != "ArrayToPointerDecay" || !c_fold(r, i, n) || n < 0l || n >= int64(r.pool[unq(r, arr.a.t)].count))
        let root = literal_path(r, arr.a, path, members)
        path = "{path}/{n}"
        return root
    }
    return null
}

//! Whether `x` reads a `const` object whose value clang's evaluator folds (`c_fold_float`).
def c_reads_folded_const(r : CIr; x : CirExpr?) : bool {
    return false if (x == null)
    return true if (x.e == "ref" && key_exists(r.ref_folds, intptr(x)))
    return c_reads_folded_const(r, x.a) || c_reads_folded_const(r, x.b) || c_reads_folded_const(r, x.c)
}

//! The value of floating expression `x` into `v` as clang's evaluator folds it
//! (`ARCHITECTURE_EXPRS.md#c-exprs-fold-floats`): each literal, operation and conversion exact and
//! then rounded to its type in the direction `#pragma STDC FENV_ROUND` puts in force; false for any
//! expression it does not fold.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-fold-floats")]
def c_fold_float(r : CIr; x : CirExpr?; var v : CFloatValue&) : bool {
    return false if (x == null || !is_float(r, x.t))
    if (x.e == "float_lit") {
        return literal_value(r, x, v)
    } elif (x.e == "cast") {
        return float_cast(r, x, v)
    } elif (x.e == "un" && (x.op == "neg" || x.op == "plus")) {
        var a : CFloatValue
        return c_fold_float(r, x.a, a) && settled(v, x.op == "neg" ? c_float_negated(a) : clone_to_move(a))
    } elif (x.e == "cond") {
        var c = 0l
        var cf : CFloatValue
        let floating = is_float(r, x.c.t)
        return false if (!(floating ? c_fold_float(r, x.c, cf) : c_fold(r, x.c, c)))
        return c_fold_float(r, (floating ? c_float_nonzero(cf) : c != 0l) ? x.a : x.b, v)
    } elif (x.e == "comma" && r.folds_automatic) {
        return discarded_folds(r, x.a) && c_fold_float(r, x.b, v)
    } elif (x.e != "bin" || (x.op != "add" && x.op != "sub" && x.op != "mul" && x.op != "div")) {
        return false
    }
    var a, b : CFloatValue
    return false if (!c_fold_float(r, x.a, a) || !c_fold_float(r, x.b, b))
    let kind = c_float_kind(r, x.t)
    let mode = c_round_mode(r)
    if (x.op == "div") {
        return settled(v, c_float_quotient(a, b, kind, mode))
    }
    return settled(v, c_float_rounded(x.op == "mul" ? c_float_product(a, b) : c_float_sum(a, b, x.op == "sub", mode), kind, mode))
}

// `value` into `v`, `v`'s old contents released; true
def private settled(var v : CFloatValue&; var value : CFloatValue) : bool {
    delete v
    v <- value
    return true
}

// the value of floating literal node `x` into `v`: its digits read in the direction in force where
// it was read (`CTypes.float_spellings`), as clang reads them
def private literal_value(r : CIr; x : CirExpr?; var v : CFloatValue&) : bool {
    let kind = c_float_kind(r, x.t)
    var read = false
    get(r.float_spellings, intptr(x)) $(known) {
        read = known.v == x.v && settled(v, c_float_exact(known.digits, kind, known.mode))
    }
    // a literal copied after its reading: its text holds a `float`'s or a double's value
    return read || settled(v, c_float_rounded(c_float_of_hex(x.v), kind, C_ROUND_NEAREST))
}

// the value of conversion node `x` to a floating type into `v`, rounded in the direction in force
def private float_cast(r : CIr; x : CirExpr?; var v : CFloatValue&) : bool {
    let ck = x.cast_kind
    let kind = c_float_kind(r, x.t)
    let mode = c_round_mode(r)
    var a : CFloatValue
    var i = 0l
    if (ck == "NoOp") {
        return c_fold_float(r, x.a, v)
    } elif (ck == "LValueToRValue") {
        return const_read(r, x.a, v) || c_literal_read(r, x.a, v) || (r.folds_consts && aggregate_read(r, x.a, v))
    } elif (ck == "FloatingCast") {
        return c_fold_float(r, x.a, a) && settled(v, c_float_rounded(a, kind, mode))
    } elif (ck != "IntegralToFloating" || x.a == null) {
        return false
    } elif (x.a.e == "cast" && x.a.cast_kind == "LValueToRValue" && const_read(r, x.a.a, a)) {
        return settled(v, c_float_rounded(a, kind, mode))
    }
    return c_fold(r, x.a, i) && settled(v, c_float_rounded(c_float_of_int(i, !r.pool[unq(r, x.a.t)].is_signed), kind, mode))
}

// the value of binary C-IR operator `op` over `a` and `b`, unsigned when `unsigned_operands`;
// false for a division by zero
def private fold_binary(op : string; unsigned_operands : bool; a, b : int64; var v : int64&) : bool {
    if ((op == "div" || op == "rem") && b == 0l) {
        return false
    } elif (op == "add" || op == "sub" || op == "mul") {
        v = op == "add" ? a + b : op == "sub" ? a - b : a * b
    } elif (op == "div" || op == "rem") {
        let ua = uint64(a)
        let ub = uint64(b)
        if (unsigned_operands) {
            v = int64(op == "div" ? ua / ub : ua % ub)
        } elif (b == -1l) {
            // the two's complement result clang folds, `LLONG_MIN / -1` wrapping, with no trap
            v = op == "div" ? int64(0ul - ua) : 0l
        } else {
            v = op == "div" ? a / b : a % b
        }
    } elif (op == "shl" || op == "shr") {
        v = op == "shl" ? int64(uint64(a) << uint64(b)) : unsigned_operands ? int64(uint64(a) >> uint64(b)) : a >> b
    } elif (op == "band" || op == "bor" || op == "bxor") {
        v = op == "band" ? (a & b) : op == "bor" ? (a | b) : (a ^ b)
    } else {
        v = truth_of(op, unsigned_operands, a, b) ? 1l : 0l
    }
    return true
}

// the truth of logical or comparison C-IR operator `op` over `a` and `b`, unsigned when
// `unsigned_operands`
def private truth_of(op : string; unsigned_operands : bool; a, b : int64) : bool {
    if (op == "land" || op == "lor") {
        return op == "land" ? a != 0l && b != 0l : a != 0l || b != 0l
    }
    let less = unsigned_operands ? uint64(a) < uint64(b) : a < b
    let greater = unsigned_operands ? uint64(a) > uint64(b) : a > b
    return op == "lt" ? less : op == "gt" ? greater : op == "le" ? !greater : op == "ge" ? !less : op == "eq" ? a == b : a != b
}

//! The value of parser expression node `n` into `v` when it is an integer constant expression
//! (C11 6.6): typed and folded by `c_fold`, the unit's one evaluator, which the type builder calls
//! for an array size (`CTypes.fold`); false for any other expression, the error set when its typing
//! refused it.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-constants")]
def c_fold_node(var r : CIr; var p : CParser; n : int; var v : int64&) : bool {
    var x = c_expr(r, p, n)
    // a floating operation makes no integer constant expression (C11 6.6p6): clang folds it only
    // where no variable-length array may stand
    let folded = x != null && !(r.vla_sizes && folds_floating(r, x)) && c_fold(r, x, v)
    delete_expr(x)
    return folded
}

// whether integer expression `x` reads a floating value other than a floating constant cast at once
// to an integer type, which an integer constant expression may hold (C11 6.6p6)
def private folds_floating(r : CIr; x : CirExpr?) : bool {
    return false if (x == null)
    if (x.e == "cast" && x.a != null && is_float(r, x.a.t)) {
        return !(x.explicit_cast && x.a.e == "float_lit")
    }
    return is_float(r, x.t) || folds_floating(r, x.a) || folds_floating(r, x.b) || folds_floating(r, x.c)
}

//! The pool type of parser expression node `n` as GNU `typeof` reads it: no conversion, its
//! qualifiers kept; -1 with the error set where the expression is not typed, and for a bit-field,
//! which clang rejects.
def c_expr_type(var r : CIr; var p : CParser; n : int) : int {
    r.unevaluated++
    var x = c_expr(r, p, n)
    r.unevaluated--
    var t = x != null ? typeof_type(r, x) : -1
    if (x != null && bitfield_width(r, x) >= 0) {
        c_reject(r, p, p.ast.nodes[n].tok, "typeof of a bit-field")
        t = -1
    }
    delete_expr(x)
    return t
}

// the type a `typeof` of expression `x` names: clang's type of it, which keeps the typedef name the
// type is written with where an rvalue's pool type is canonical - a cast's type name, a read
// lvalue's declared type, a written pointer's pointee under a subscript or a dereference, a call's
// declared result, a comma's right operand, an assignment's (a compound one's too) and an increment's
// operand, an arithmetic operator's or a conditional's common type (`common_written`), a shift's or
// a unary `-`, `+` or `~`'s operand unless promoted, pointer arithmetic's pointer; `x.t` where none is
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private typeof_type(var r : CIr; x : CirExpr?) : int {
    var w = -1
    if (x.e == "cast" && x.explicit_cast) {
        w = r.cast_types?[intptr(x)] ?? -1
    } elif (x.e == "cast" && x.cast_kind == "LValueToRValue") {
        w = unq_written(r, typeof_type(r, x.a))
    } elif (x.e == "index" || (x.e == "un" && x.op == "deref")) {
        let held = typeof_type(r, x.e == "index" ? x.base : x.a)
        w = kind_of(r, held) == "ptr" ? r.pool[held].to : -1
    } elif (x.e == "call" && is_ptr(r, x.fn.t)) {
        w = unq_written(r, r.pool[r.pool[x.fn.t].to].ret)
    } elif (x.e == "comma") {
        w = typeof_type(r, x.b)
    } elif (x.e == "assign" || (x.e == "un" && key_exists(STEP_OPS, x.op))) {
        w = unq_written(r, typeof_type(r, x.a))
    } elif (x.e == "un" && (x.op == "neg" || x.op == "plus" || x.op == "bnot")) {
        w = operand_written(r, x.a)
    } elif (x.e == "bin" && (x.op == "shl" || x.op == "shr")) {
        w = operand_written(r, x.a)
    } elif (x.e == "bin" && is_ptr(r, x.t)) {
        w = operand_written(r, is_ptr(r, x.a.t) ? x.a : x.b)
    } elif ((x.e == "bin" && key_exists(COMMON_TYPE_OPS, x.op)) || (x.e == "cond" && is_arith(r, x.t))) {
        w = common_written(r, x.a, x.b)
    } elif (x.e == "cond") {
        let a = typeof_type(r, x.a)
        let b = typeof_type(r, x.b)
        w = common_sugar(r, a, b)
    }
    return w >= 0 && c_same_type(r, w, x.t) ? w : x.t
}

// the increments and decrements, typed by their operand
let private STEP_OPS <- {"preinc", "predec", "postinc", "postdec"}

// the binary operators typed by the usual arithmetic conversions' common type
let private COMMON_TYPE_OPS <- {"add", "sub", "mul", "div", "rem", "band", "bor", "bxor"}

// the type `typeof_type` gives operand `x` of an operator, -1 where an implicit conversion made its
// type (a promotion, the usual arithmetic conversions): clang's type then names no typedef
def private operand_written(var r : CIr; x : CirExpr?) : int {
    return -1 if (x.e == "cast" && !x.explicit_cast && x.cast_kind != "LValueToRValue")
    return typeof_type(r, x)
}

// clang's common type of arithmetic operands `a` and `b`, each converted to it: the type of the one
// no conversion reached, where both are reached by none their common sugar (`common_sugar`), -1
// for none
def private common_written(var r : CIr; a, b : CirExpr?) : int {
    let wa = operand_written(r, a)
    let wb = operand_written(r, b)
    return wa < 0 ? wb : wb < 0 ? wa : common_sugar(r, wa, wb)
}

// clang's common sugar of pool types `a` and `b` (`getCommonSugaredType`): the first entry of
// `b`'s chain of typedef and qualifier entries (`written`) that `a`'s chain holds, the typedef both
// are written with or one written with the other; -1 for none
def private common_sugar(r : CIr; a, b : int) : int {
    return -1 if (a < 0 || b < 0)
    var on_a : table<int>
    var w = a
    while (w >= 0) {
        on_a |> insert(w)
        w = r.written[w]
    }
    w = b
    while (w >= 0 && !key_exists(on_a, w)) {
        w = r.written[w]
    }
    return w
}

// pool type `t` without its own qualifiers, the typedef name it is written with kept
def private unq_written(r : CIr; t : int) : int {
    var w = t
    while (r.quals[w] != 0 && r.written[w] >= 0) {
        w = r.written[w]
    }
    return w
}

//! The value of parser expression node `n`, an integer constant expression, into `v` and its pool
//! type, unqualified, into `t`; false when it is none.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-constants")]
def c_fold_node_type(var r : CIr; var p : CParser; n : int; var v : int64&; var t : int&) : bool {
    var x = c_expr(r, p, n)
    let folded = x != null && c_fold(r, x, v)
    t = x != null ? r.unqualified[x.t] : -1
    delete_expr(x)
    return folded
}

//! Whether `x` is a null pointer constant (C11 6.3.2.3p3): an integer constant expression of value
//! 0, or one cast to `void *`.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-constants")]
def c_is_null(r : CIr; x : CirExpr?) : bool {
    var v = 1l
    if (is_int(r, x.t)) {
        return c_fold(r, x, v) && v == 0l
    }
    return x.e == "cast" && x.cast_kind == "NullToPointer" && is_void_ptr(r, x.t)
}

//! The composite of pool types `a` and `b` (C11 6.2.7p3), -1 for incompatible ones: qualifiers
//! must match at every level, an array of unknown size takes the other's size, a function with no
//! parameter the other's list (the pool keeps no prototype mark, so `()` and `(void)` are one).
def c_composite(var r : CIr; a, b : int) : int {
    return a if (a == b)
    return -1 if (r.quals[a] != r.quals[b])
    // copies: the pool grows below, which moves its elements
    let x := r.pool[a]
    let y := r.pool[b]
    // an enum and its integer type are compatible; the composite is the integer (C11 6.7.2.2p4)
    return b if (enum_of_int(r, a, b))
    return a if (enum_of_int(r, b, a))
    return -1 if (x.k != y.k)
    if (x.k == "ptr") {
        let to = c_composite(r, x.to, y.to)
        return -1 if (to < 0)
        let ptr = c_pointer(r, to)
        return c_qualified(r, ptr, r.quals[a])
    } elif (x.k == "array") {
        let elem = c_composite(r, x.elem, y.elem)
        return -1 if (elem < 0 || (x.count >= 0 && y.count >= 0 && x.count != y.count))
        return c_array(r, elem, x.count >= 0 ? x.count : y.count)
    } elif (x.k == "func") {
        return composite_function(r, a, b, x, y)
    }
    return -1
}

// the composite of function types `a` and `b` (`x` and `y`, their copies), -1 for incompatible
// ones; the pool's parameter types have no qualifier of their own already (C11 6.7.6.3p15)
def private composite_function(var r : CIr; a, b : int; x, y : CirType) : int {
    let ret = c_composite(r, x.ret, y.ret)
    return -1 if (ret < 0)
    let x_open = empty(x.params) && !x.variadic
    let y_open = empty(y.params) && !y.variadic
    return (y_open ? a : b) if (x_open || y_open)
    return -1 if (length(x.params) != length(y.params) || x.variadic != y.variadic)
    var params : array<int>
    params |> reserve(length(x.params))
    for (p, q in x.params, y.params) {
        let c = c_composite(r, p, q)
        return -1 if (c < 0)
        params |> push(c)
    }
    return c_function(r, ret, params, x.variadic)
}

// the composite of the types pointers `a` and `b` point at, their own qualifiers aside (an array's
// element's too); -1 for incompatible ones
def private pointee_composite(var r : CIr; a, b : int) : int {
    let to_a = unqualified_object(r, r.pool[a].to)
    let to_b = unqualified_object(r, r.pool[b].to)
    return c_composite(r, to_a, to_b)
}

// whether pointer types `from` and `to` differ in qualifiers below their pointees only, through
// pointer levels alone (`char **` and `const char **`): clang takes such an assignment with a
// warning (`incompatible-pointer-types-discards-qualifiers`)
def private nested_qualifiers(var r : CIr; from, to : int) : bool {
    var a = from
    var b = to
    while (is_ptr(r, a) && is_ptr(r, b)) {
        a = unq(r, r.pool[a].to)
        b = unq(r, r.pool[b].to)
    }
    return unqualified_object(r, a) == unqualified_object(r, b)
}

// whether a pointer of pool type `from` assigns to one of type `to` (C11 6.5.16.1p1): pointers to
// compatible types, their own qualifiers aside, or one to `void`; and, as clang takes them with a
// warning, pointers to integer types of one rank that differ in sign (`pointer-sign`) and pointers
// that differ in qualifiers through pointer levels
def private pointers_assign(var r : CIr; from, to : int) : bool {
    return true if (points_at_void(r, from) || points_at_void(r, to))
    // an enum's pointee counts as its integer type
    let a = integer_of(r, unq(r, r.pool[from].to))
    let b = integer_of(r, unq(r, r.pool[to].to))
    return true if (is_int(r, a) && is_int(r, b) && rank(r, a) == rank(r, b))
    return pointee_composite(r, from, to) >= 0 || nested_qualifiers(r, from, to)
}

//! `x` converted as by assignment to pool type `to` (C11 6.5.16.1, clang's copy initialization):
//! read as a value, then cast by the two types; `to`'s own qualifiers are dropped first. A pair
//! of types clang rejects - an integer and a pointer either way but a null pointer constant and
//! `_Bool`, pointers to incompatible types, a value of no scalar type for a scalar - is invalid C,
//! null with the error set at token `tok`.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-slots")]
def c_assigned(var r : CIr; p : CParser; var x : CirExpr?; target, tok : int) : CirExpr? {
    let to = unq(r, target)
    let is_null = c_is_null(r, x)
    var v = c_rvalue(r, x)
    return v if (c_same_type(r, v.t, to))
    if (is_arith(r, to) && is_arith(r, v.t)) {
        return c_implicit(r, v, to, arith_kind(r, v.t, to))
    } elif (is_ptr(r, to) && is_null) {
        return c_implicit(r, v, to, "NullToPointer")
    } elif (is_ptr(r, to) && is_ptr(r, v.t) && pointers_assign(r, v.t, to)) {
        return c_implicit(r, v, to, c_bare(r, v.t) == c_bare(r, to) ? "NoOp" : "BitCast")
    } elif (is_bool(r, to) && is_ptr(r, v.t)) {
        return c_implicit(r, v, to, "PointerToBoolean")
    }
    c_reject(r, p, tok, "a value of this type in a slot of that type")
    return null
}

// the castKind of explicit cast of value `v` to pool type `to`, "" for a pair clang refuses
def private explicit_kind(var r : CIr; v : CirExpr?; to : int) : string {
    let from = v.t
    if (kind_of(r, to) == "void") {
        return "ToVoid"
    } elif (c_bare(r, from) == c_bare(r, to)) {
        return "NoOp"
    } elif (is_arith(r, to) && is_arith(r, from)) {
        return arith_kind(r, from, to)
    } elif (is_ptr(r, to)) {
        return c_is_null(r, v) && is_int(r, from) ? "NullToPointer" : is_int(r, from) ? "IntegralToPointer" : is_ptr(r, from) ? "BitCast" : ""
    } elif (is_ptr(r, from)) {
        return is_bool(r, to) ? "PointerToBoolean" : is_int(r, to) ? "PointerToIntegral" : ""
    }
    return ""
}

// the C-IR operator of a binary operator token
def private binary_op(k : int) : string {
    let ops <- {'+' => "add", '-' => "sub", '*' => "mul", '/' => "div", '%' => "rem",
                int(CTok.SHL) => "shl", int(CTok.SHR) => "shr", '<' => "lt", '>' => "gt", int(CTok.LE) => "le",
                int(CTok.GE) => "ge", int(CTok.EQ) => "eq", int(CTok.NE) => "ne", '&' => "band", '|' => "bor",
                '^' => "bxor", int(CTok.AND_AND) => "land", int(CTok.OR_OR) => "lor"}
    return ops?[k] ?? ""
}

// the C-IR operator of a compound assignment token, "" for plain `=`
def private assign_op(k : int) : string {
    let ops <- {int(CTok.MUL_ASSIGN) => "mul", int(CTok.DIV_ASSIGN) => "div", int(CTok.MOD_ASSIGN) => "rem",
                int(CTok.ADD_ASSIGN) => "add", int(CTok.SUB_ASSIGN) => "sub", int(CTok.SHL_ASSIGN) => "shl",
                int(CTok.SHR_ASSIGN) => "shr", int(CTok.AND_ASSIGN) => "band", int(CTok.XOR_ASSIGN) => "bxor",
                int(CTok.OR_ASSIGN) => "bor"}
    return ops?[k] ?? ""
}

// the pool type of `ptrdiff_t`, the dialect's pointer-wide signed integer
def private ptrdiff_t(var r : CIr) : int => c_builtin(r, r.tu.target.long_w == r.tu.target.ptr_w ? "long" : "long long")

//! The pool type of `size_t`, the dialect's pointer-wide unsigned integer.
def c_size_t(var r : CIr) : int => c_builtin(r, r.tu.target.long_w == r.tu.target.ptr_w ? "unsigned long" : "unsigned long long")

// a binary operator `op` over `a` and `b` at token `tok`, each operand converted as C11 6.5.5 to
// 6.5.14 say: arithmetic by the usual arithmetic conversions, a shift's operands each promoted, a
// pointer operand read, a null pointer constant compared against a pointer converted to it
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-operands")]
def private binary(var r : CIr; p : CParser; op : string; var a, b : CirExpr?; tok : int) : CirExpr? {
    if (!operands_valid(r, op, a.t, b.t)) {
        c_reject(r, p, tok, "this operator on operands of these types")
        return null
    }
    if (op == "land" || op == "lor") {
        a = c_promote(r, a)
        b = c_promote(r, b)
        return new CirExpr(e = "bin", t = int_t(r), op = op, a = a, b = b)
    } elif (op == "shl" || op == "shr") {
        a = c_promote(r, a)
        b = c_promote(r, b)
        return new CirExpr(e = "bin", t = a.t, op = op, a = a, b = b)
    }
    let a_null = c_is_null(r, a)
    let b_null = c_is_null(r, b)
    let compare = op == "lt" || op == "gt" || op == "le" || op == "ge" || op == "eq" || op == "ne"
    let pa = kind_of(r, a.t) == "array" || kind_of(r, a.t) == "func" || is_ptr(r, a.t)
    let pb = kind_of(r, b.t) == "array" || kind_of(r, b.t) == "func" || is_ptr(r, b.t)
    if (!pa && !pb) {
        let common = c_arith(r, a, b)
        var x = new CirExpr(e = "bin", t = compare ? int_t(r) : common, op = op, a = a, b = b)
        return c_fp_constrained(r) ? x : c_nan_signed(r, x)
    } elif (compare) {
        a = c_rvalue(r, a)
        b = c_rvalue(r, b)
        if (is_int(r, b.t)) {
            b = c_implicit(r, b, a.t, b_null ? "NullToPointer" : "IntegralToPointer")
        } elif (is_int(r, a.t)) {
            a = c_implicit(r, a, b.t, a_null ? "NullToPointer" : "IntegralToPointer")
        } elif (!c_same_type(r, a.t, b.t)) {
            if (a_null && !b_null) {
                a = c_implicit(r, a, b.t, "BitCast")
            } else {
                b = c_implicit(r, b, a.t, "BitCast")
            }
        }
        return new CirExpr(e = "bin", t = int_t(r), op = op, a = a, b = b)
    } elif (op == "sub" && pa && pb) {
        a = c_rvalue(r, a)
        b = c_rvalue(r, b)
        if (pointee_composite(r, a.t, b.t) < 0) {
            c_reject(r, p, tok, "a difference of pointers to incompatible types")
            return null
        }
        return new CirExpr(e = "bin", t = ptrdiff_t(r), op = op, a = a, b = b)
    }
    // pointer arithmetic: `operands_valid` took no other operator with a pointer operand
    a = pa ? c_rvalue(r, a) : c_promote(r, a)
    b = pb ? c_rvalue(r, b) : c_promote(r, b)
    return new CirExpr(e = "bin", t = pa ? a.t : b.t, op = op, a = a, b = b)
}

// whether pool type `t` decays to or is a pointer
def private pointer_like(r : CIr; t : int) : bool => is_ptr(r, t) || kind_of(r, t) == "array" || kind_of(r, t) == "func"

// whether binary C-IR operator `op` takes operands of pool types `a` and `b` (C11 6.5.5 to
// 6.5.14): integers for `%`, the shifts and the bitwise operators; arithmetic for `*` and `/`;
// arithmetic, or a pointer and an integer, for `+`; that, or two pointers, for `-`; arithmetic, or
// a pointer and a pointer or an integer, for a comparison; scalars for `&&` and `||`
def private operands_valid(r : CIr; op : string; a, b : int) : bool {
    let pa = pointer_like(r, a)
    let pb = pointer_like(r, b)
    if (op == "rem" || op == "shl" || op == "shr" || op == "band" || op == "bor" || op == "bxor") {
        return is_int(r, a) && is_int(r, b)
    } elif (op == "mul" || op == "div") {
        return is_arith(r, a) && is_arith(r, b)
    } elif (op == "add") {
        return (is_arith(r, a) && is_arith(r, b)) || (pa && is_int(r, b)) || (is_int(r, a) && pb)
    } elif (op == "sub") {
        return (is_arith(r, a) && is_arith(r, b)) || (pa && (is_int(r, b) || pb))
    } elif (op == "land" || op == "lor") {
        return (is_arith(r, a) || pa) && (is_arith(r, b) || pb)
    }
    return (is_arith(r, a) && is_arith(r, b)) || (pa && (pb || is_int(r, b))) || (is_int(r, a) && pb)
}

// the pool type of an integer literal of value `v`: the first of `candidates` (spellings) that
// holds it; -1 for none
def private literal_type(var r : CIr; v : uint64; candidates : array<string>) : int {
    for (spell in candidates) {
        let t = c_builtin(r, spell)
        let w = r.pool[t].w
        let limit = r.pool[t].is_signed ? (1ul << uint64(w - 1)) - 1ul : (w >= 64 ? 0xFFFFFFFFFFFFFFFFul : (1ul << uint64(w)) - 1ul)
        return t if (v <= limit)
    }
    return -1
}

// the types an integer literal may take, in order (C11 6.4.4.1p5), by its `u` suffix, its count of
// `l`s and whether it is decimal
def private literal_candidates(unsigned_suffix : bool; longs : int; decimal : bool) : array<string> {
    if (unsigned_suffix) {
        return <- longs == 0 ? ["unsigned int", "unsigned long", "unsigned long long"] : longs == 1 ? ["unsigned long", "unsigned long long"] : ["unsigned long long"]
    } elif (longs == 0) {
        return <- decimal ? ["int", "long", "long long"] : ["int", "unsigned int", "long", "unsigned long", "long long", "unsigned long long"]
    } elif (longs == 1) {
        return <- decimal ? ["long", "long long"] : ["long", "unsigned long", "long long", "unsigned long long"]
    }
    return <- decimal ? ["long long"] : ["long long", "unsigned long long"]
}

// an integer literal node from token `tok` (C11 6.4.4.1): its value and the type its base, suffix
// and value give; under msvc an `ll` literal without `u` that `long long` does not hold is a
// wrapped `long long`, as clang's MSVC compatibility types it
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-literals")]
def private int_literal(var r : CIr; var p : CParser; tok : int) : CirExpr? {
    let span = c_span(p.unit, tok)
    let num = pp_number_read(span.data, span.len, p.unit.pp.eval.target.ms_extensions)
    let refused = num.imaginary ? "the imaginary constant" : num.bit_int ? "the _BitInt constant" : num.ms_width == 128 ? "the __int128 constant" : ""
    if (!empty(refused)) {
        c_refuse(r, p, tok, "{refused} '{c_spelling(p.unit, tok)}'")
        return null
    }
    if (num.ms_width != 0) {
        return ms_int_literal(r, num)
    }
    let decimal = num.radix == 10
    if (is_msvc(r.tu.target) && num.longs == 2 && !num.unsigned && num.value > 0x7FFFFFFFFFFFFFFFul) {
        // clang's MSVC compatibility: an `ll` literal past `long long` stays `long long`, wrapped
        return new CirExpr(e = "int_lit", t = c_builtin(r, "long long"), v = int_lit_text(int64(num.value), 64, true))
    }
    // a decimal one past `long long` is clang's `unsigned long long`, "interpreting as unsigned"
    let t = literal_type(r, num.value, literal_candidates(num.unsigned, num.longs, decimal))
    return new CirExpr(e = "int_lit", t = t < 0 ? c_builtin(r, "unsigned long long") : t, v = int_lit_text(int64(num.value), 64, false))
}

// an integer literal with a Microsoft `i8` to `i64` suffix, as clang types it for its MSVC targets:
// `char`, `short`, `int` or `long long`, unsigned under `u`, its value cut to that width
def private ms_int_literal(var r : CIr; num : PpNumber) : CirExpr? {
    let spell = num.ms_width == 8 ? "char" : num.ms_width == 16 ? "short" : num.ms_width == 32 ? "int" : "long long"
    return new CirExpr(e = "int_lit", t = c_builtin(r, num.unsigned ? "unsigned {spell}" : spell), v = int_lit_text(int64(num.value), num.ms_width, !num.unsigned))
}

//! The string literal node of the `count` adjacent literals from token `first`: its bytes, the
//! NUL appended, typed `char[N]`, a `u8` one and a raw one (`R`, `u8R`: its bytes as written)
//! among them; null with the error set for a wide one (`L`, `u`, `U`).
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-literals")]
def c_string_literal(var r : CIr; var p : CParser; first, count : int) : CirExpr? {
    var x = new CirExpr(e = "str_lit")
    for (t in range(first, first + count)) {
        let spelled = c_spelling(p.unit, t)
        if (c_wide_string(spelled)) {
            c_refuse(r, p, first, "a wide string literal")
            unsafe {
                delete x
            }
            return null
        }
        c_string_bytes(spelled, x.bytes)
    }
    x.bytes |> push(0u8)
    x.t = c_array(r, c_builtin(r, "char"), length(x.bytes))
    return x
}

// the value of the escape whose backslash is at `at` of `text` and the index past it, as clang's
// literal parser reads it (`pp_read_escape`), held at 32 bits: a UCN its code point
def private escape_unit(text : array<uint8>#; at, stop : int) : tuple<v : int64; next : int> {
    var diags : array<PpEscapeDiag>
    let esc = pp_read_escape(unsafe(addr<uint8 const?>(text[0])), at, stop, 0xFFFFFFFFul, false, diags)
    return (v = int64(esc.value), next = esc.next)
}

// the values of the characters between the quotes of a wide character constant's spelling (C11
// 6.4.4.4p9-11): each escape's (`escape_unit`), and a UTF-8 sequence of the source its code point
def private wide_units(spelled : string) : array<int64> {
    var units : array<int64>
    peek_data(spelled) $(text) {
        let stop = length(text) - 1
        var i = 1
        while (i < stop) {
            let b = int(text[i])
            i++
            if (b == '\\') {
                let unit = escape_unit(text, i - 1, stop)
                units |> push(unit.v)
                i = unit.next
                continue
            }
            let size = b < 0x80 ? 1 : b < 0xE0 ? 2 : b < 0xF0 ? 3 : 4
            var code = size == 1 ? b : b & (0xFF >> (size + 1))
            for (_ in range(1, size)) {
                code = (code << 6) | (int(text[i]) & 0x3F)
                i++
            }
            units |> push(int64(code))
        }
    }
    return <- units
}

// a character constant node from token `tok` (C11 6.4.4.4) as clang's literal parser values it:
// plain, an `int` of the one byte it holds, read as the dialect's plain `char` does, or of its bytes
// in turn, the last four kept (a multi-character constant); `L`, `u` or `U`, of the dialect's
// `wchar_t` (`int`, msvc's `unsigned short`), `char16_t` or `char32_t`, the one character it holds
// held in that type; the C token reader has refused one clang refuses
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-literals")]
def private char_literal(var r : CIr; var p : CParser; tok : int) : CirExpr? {
    let spelled = c_spelling(p.unit, tok)
    let quote = find(spelled, "'")
    let prefix = slice(spelled, 0, quote)
    if (empty(prefix)) {
        var bytes : array<uint8>
        c_string_bytes(spelled, bytes)
        if (length(bytes) == 1) {
            return new CirExpr(e = "int_lit", t = int_t(r), v = "{int(bytes[0])}", is_char = true)
        }
        var acc = 0u
        for (b in bytes) {
            acc = (acc << 8u) | uint(b)
        }
        return new CirExpr(e = "int_lit", t = int_t(r), v = "{int(acc)}", is_char = true)
    }
    let units <- wide_units(slice(spelled, quote))
    let wide = is_msvc(r.tu.target) ? "unsigned short" : "int"
    let spell = prefix == "L" ? wide : prefix == "u" ? "unsigned short" : "unsigned int"
    let code = uint(units[0])
    let v = spell == "int" ? int64(int(code)) : int64(code)
    return new CirExpr(e = "int_lit", t = c_builtin(r, spell), v = "{v}", is_char = true)
}

// a floating literal node from token `tok` (C11 6.4.4.2): `float` with an `f` suffix, `long
// double` with an `l`, else `double`; its value as Dumper A spells it (`c_float_literal`)
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-literals")]
def private float_literal(var r : CIr; var p : CParser; tok : int) : CirExpr? {
    let span = c_span(p.unit, tok)
    let num = pp_number_read(span.data, span.len, p.unit.pp.eval.target.ms_extensions)
    let refused = num.imaginary ? "the imaginary constant" : num.float_kind == 'q' ? "the __float128 constant" : num.float_kind == 16 ? "the _Float16 constant" : ""
    if (!empty(refused)) {
        c_refuse(r, p, tok, "{refused} '{c_spelling(p.unit, tok)}'")
        return null
    }
    let spelled = c_spelling(p.unit, tok)
    let last = to_lower(slice(spelled, length(spelled) - 1))
    let kind = last == "f" ? "float" : last == "l" ? "long double" : "double"
    let digits = kind == "double" ? spelled : slice(spelled, 0, length(spelled) - 1)
    let mode = c_round_mode(r)
    var x = new CirExpr(e = "float_lit", t = c_builtin(r, kind), v = c_float_literal(digits, kind, mode))
    r.float_spellings[intptr(x)] = (v = x.v, digits = digits, mode = mode, tok = tok)
    return x
}

//! The rounding direction `#pragma STDC FENV_ROUND` puts in force where the builder reads (`r.fp`):
//! nearest for none and for `FE_DYNAMIC`, whose constants clang folds to nearest.
def c_round_mode(r : CIr) : int => round_mode_of(r.fp)

// the rounding direction options `o` put in force (`c_round_mode`)
def private round_mode_of(o : CFpOptions) : int {
    let m = o.round
    return (m == PpFpRound.upward ? C_ROUND_UP : m == PpFpRound.downward ? C_ROUND_DOWN : m == PpFpRound.toward_zero ? C_ROUND_ZERO
        : m == PpFpRound.to_nearest_from_zero ? C_ROUND_AWAY : C_ROUND_NEAREST)
}

//! Whether clang's code generation computes the floating operations at run time where the builder
//! reads: in a function it decides for the whole function (`r.fn_constrained`, `c_fn_constrained`),
//! elsewhere by the options in force (`r.fp`) - its constrained floating point, which folds only
//! what its evaluator folds for an initializer.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-nan-signs")]
def c_fp_constrained(r : CIr) : bool => r.fn_constrained || constrained_options(r.fp)

// whether options `o` constrain floating point: a directed rounding, `FENV_ACCESS ON` or an exception
// mode other than ignore
def private constrained_options(o : CFpOptions) : bool => round_mode_of(o) != C_ROUND_NEAREST || o.fenv_access || c_fp_exceptions(o) != PpFpExceptions.ignore

//! Whether the function whose body is compound node `body` computes in constrained floating point, as
//! clang's -O0 build decides for a function as a whole: the options in force at its body's or any
//! inner block's `{` (a file-scope pragma's included) constrain it (`c_fp_constrained`), an inner
//! `FE_TONEAREST` block and the code before and after a constrained block alike.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-nan-signs")]
def c_fn_constrained(p : CParser; body : CNodeRec) : bool {
    return true if (constrained_options(c_fp_at(p, body.tok)))
    for (tok, state in keys(p.fp_at), values(p.fp_at)) {
        return true if (tok > body.tok && tok <= body.last && constrained_options(p.fp_states[state]))
    }
    return false
}

//! Floating operation `x` negated where clang folds it to a NaN from operands that are none
//! (`0/0`, `inf - inf`, `0 * inf`): clang's NaN is positive, das's run-time one on x86-64 negative;
//! else `x`.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-nan-signs")]
def c_nan_signed(var r : CIr; var x : CirExpr?) : CirExpr? {
    return x if (!is_float(r, x.t))
    var v, a, b : CFloatValue
    return x if (!c_fold_float(r, x, v) || !v.nan || !c_fold_float(r, x.a, a) || a.nan || !c_fold_float(r, x.b, b) || b.nan)
    return new CirExpr(e = "un", op = "neg", t = x.t, a = x)
}

//! Expression `x` with each floating literal whose value is a NaN (a fold, `c_float_node`) replaced
//! by `-(0.0 / 0.0)` of the literal's type, positive as clang's, negated for a negative one, which
//! takes the literal's mark: a NaN fold keeps that form until a NaN result's sign is ruled (fix queue
//! row 307).
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-special-values")]
def c_nan_values_built(var r : CIr; var x : CirExpr?) : CirExpr? {
    return x if (x == null)
    if (x.e == "float_lit") {
        let neg = starts_with(x.v, "-")
        return x if ((neg ? slice(x.v, 1) : x.v) != C_NAN_TEXT)
        let u = x.t
        let zero = c_float_text(c_float_of_int(0l, false), c_float_kind(r, u)).text
        var q = new CirExpr(e = "un", op = "neg", t = u, a = new CirExpr(e = "bin", op = "div", t = u, a = new CirExpr(e = "float_lit", t = u, v = zero), b = new CirExpr(e = "float_lit", t = u, v = zero)))
        if (neg) {
            q = new CirExpr(e = "un", op = "neg", t = u, a = q)
            c_take_marks(q, x)
        }
        r.float_spellings |> erase(intptr(x))
        delete_expr(x)
        return q
    }
    x.a = c_nan_values_built(r, x.a)
    x.b = c_nan_values_built(r, x.b)
    x.c = c_nan_values_built(r, x.c)
    x.fn = c_nan_values_built(r, x.fn)
    x.base = c_nan_values_built(r, x.base)
    x.i = c_nan_values_built(r, x.i)
    x.init = c_nan_values_built(r, x.init)
    for (k in range(length(x.args))) {
        x.args[k] = c_nan_values_built(r, x.args[k])
    }
    for (item in x.init_items) {
        item.v = c_nan_values_built(r, item.v)
    }
    return x
}

//! The floating kind of pool type `t` as `c_floats.das` reads it: `float`, `double`, or `long double`,
//! a double in the C-IR (`docs/c-ir-spec.md`, the `float` kind).
def c_float_kind(r : CIr; t : int) : string => r.pool[unq(r, t)].spell

//! The size in bytes Dumper A gives pool type `t` (`c_type_size`); -1 for one it has none for.
def c_size_of(r : CIr; t : int) : int64 => c_type_size(r, t)

//! Whether pool type `t`, through its arrays, is a record the look-ahead built before its
//! definition, which token `tok` stands before: incomplete there, as clang reads it.
def c_defined_later(r : CIr; t, tok : int) : bool {
    var u = unq(r, t)
    while (r.pool[u].k == "array") {
        u = unq(r, r.pool[u].elem)
    }
    return (r.complete_from?[u] ?? -1) > tok
}

// whether pool type `t` is an array of variable length, or an array of such arrays
def private variable_length(r : CIr; t : int) : bool {
    var u = unq(r, t)
    while (r.pool[u].k == "array" && r.pool[u].count != C_VARIABLE_COUNT) {
        u = unq(r, r.pool[u].elem)
    }
    return r.pool[u].k == "array"
}

// a `sizeof` node of pool type `of_t` at token `tok`, its operand expression (or null) kept in
// `a` until `c_exprs_use` has interned its types; the size of a record defined only after `tok`
// is invalid C
def private sizeof_node(var r : CIr; var p : CParser; of_t : int; var operand : CirExpr?; tok : int) : CirExpr? {
    return null if (!c_tag_complete(r, p))
    if (variable_length(r, of_t)) {
        return new CirExpr(e = "sizeof_variable", t = c_size_t(r), of_t = of_t, a = operand)
    } elif (c_defined_later(r, of_t, tok)) {
        c_reject(r, p, tok, "sizeof of a struct or union defined only after it")
        return null
    } elif (c_holds_jmp(r, of_t)) {
        c_refuse(r, p, tok, "sizeof of glibc's `jmp_buf`", ", which Dumper A holds as a 4-byte record")
        return null
    }
    // a function type's size is GNU's 1, as clang and Dumper A give it
    let size = kind_of(r, unq(r, of_t)) == "func" ? 1l : c_size_of(r, of_t)
    if (size < 0l) {
        c_refuse(r, p, tok, "sizeof of a type without a size")
        return null
    }
    return new CirExpr(e = "sizeof_v", t = c_size_t(r), trait_v = uint64(size), of_t = of_t, a = operand)
}

// a call of `fn`, by name the identifier `sym` (-1 for another callee), with the argument nodes
// `n_args` (a list) at token `tok`: the callee read, each
// argument converted to its parameter's type, or, past the parameters or with no prototype, by the
// default argument promotions; an old-style definition's call to its promoted parameter types; a
// C library function redeclared with another integer result typed by the library's, converted to
// the declared one
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-slots")]
def private call(var r : CIr; var p : CParser; var fn : CirExpr?; n_args, tok, sym : int) : CirExpr? {
    var old_style = -1
    var proto = true
    var builtin = -1
    var named_function = false
    var custom = false
    var va_lists = false
    if (sym >= 0) {
        let id = r.ids?[sym] ?? CId(t = -1, old_style = -1)
        old_style = id.old_style
        proto = id.proto
        custom = id.custom
        va_lists = id.va_builtin
        builtin = id.builtin ? id.t : -1
        named_function = id.is_function || id.builtin
    }
    var callee = builtin >= 0 ? cast_node(fn, c_pointer(r, builtin), "FunctionToPointerDecay") : c_rvalue(r, fn)
    let target = is_ptr(r, callee.t) ? r.pool[callee.t].to : -1
    if (target < 0 || kind_of(r, target) != "func") {
        c_refuse(r, p, tok, "a call of a value that is no function")
        return null
    }
    let shape = old_style >= 0 ? old_style : unq(r, target)
    let params := r.pool[shape].params
    // a prototype fixes the count of arguments: a call to a declared function with one, or through
    // a type with parameters - a pointer variable's (a type of no parameter may be `()`, which
    // fixes none)
    let fixed = named_function ? proto : !empty(params) || r.pool[shape].variadic
    var given = 0
    var counted = n_args
    while (counted >= 0) {
        given++
        counted = p.ast.nodes[counted].next
    }
    if (fixed && (given < length(params) || (given > length(params) && !r.pool[shape].variadic))) {
        c_reject(r, p, tok, "a call with {given} arguments of a function whose prototype has {length(params)}")
        return null
    }
    var x = new CirExpr(e = "call", t = unq(r, r.pool[target].ret), fn = callee)
    var arg = n_args
    while (arg >= 0) {
        var a = c_expr(r, p, arg)
        return null if (a == null)
        let idx = length(x.args)
        if (custom) {
            // clang checks the operands itself and converts none but to a value
            a = c_rvalue(r, a)
        } elif (va_lists) {
            a = va_list_argument(r, p, a, idx < length(params) ? params[idx] : -1, p.ast.nodes[arg].tok)
            return null if (a == null)
        } elif (idx < length(params)) {
            a = c_assigned(r, p, a, params[idx], p.ast.nodes[arg].tok)
            return null if (a == null)
        } else {
            a = c_promote(r, a)
            if (is_float(r, a.t) && r.pool[a.t].w == 32) {
                a = c_implicit(r, a, c_builtin(r, "double"), "FloatingCast")
            }
        }
        x.args |> push(a)
        arg = p.ast.nodes[arg].next
    }
    return finished_call(r, p, x, sym, custom || va_lists, tok)
}

// call `x` of the identifier `sym` (-1 for another callee) at token `tok` checked and finished: a
// builtin clang checks itself (`checked`) its operands' checks, a C library function redeclared with
// another result the library's result converted to the declared one; null with the error set
def private finished_call(var r : CIr; var p : CParser; var x : CirExpr?; sym : int; checked : bool; tok : int) : CirExpr? {
    if (checked && !builtin_operands(r, p, c_symbol_text(p.unit, sym), x, tok)) {
        delete_expr(x)
        return null
    }
    if (sym >= 0 && (r.ids?[sym] ?? CId(t = -1, old_style = -1)).builtin) {
        x = folded_fp_builtin(r, c_symbol_text(p.unit, sym), x)
    }
    let library_ret = sym >= 0 ? r.library_results?[sym] ?? -1 : -1
    if (library_ret >= 0) {
        // clang calls the library's function: its result, converted to the declared type
        let declared = x.t
        x.t = library_ret
        return cast_node(x, declared, "IntegralCast")
    }
    return x
}

// the quiet comparisons, which clang checks itself
let private QUIET_COMPARES <- {"__builtin_isgreater", "__builtin_isgreaterequal", "__builtin_isless", "__builtin_islessequal", "__builtin_islessgreater", "__builtin_isunordered"}

// the type-generic builtins of one floating operand
let private FLOAT_CLASSIFIERS <- {"__builtin_signbit", "__builtin_isinf", "__builtin_isfinite", "__builtin_isnan", "__builtin_isnormal"}

// the copysign builtins, whose call of constant operands clang folds as the comparisons'
let private COPYSIGNS <- {"__builtin_copysign", "__builtin_copysignf", "__builtin_copysignl"}

// call `x` of builtin `name` as clang's -O0 build stores it: a copysign or quiet comparison whose
// two operands clang's evaluator folds (`c_fold_float`, in the direction in force; under `FENV_ACCESS
// ON` no inexact operand) is the literal of its fold, the first operand's magnitude with the
// second's sign or the comparison's 0 or 1, a NaN unordered; any other call stays `x`
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-fold-floats")]
def private folded_fp_builtin(var r : CIr; name : string; var x : CirExpr?) : CirExpr? {
    let copysign = key_exists(COPYSIGNS, name)
    return x if ((!copysign && !key_exists(QUIET_COMPARES, name)) || length(x.args) != 2)
    var a, b : CFloatValue
    return x if (!clang_fold(r, x.args[0], a) || !clang_fold(r, x.args[1], b) || (r.fp.fenv_access && (inexact_operand(r, x.args[0]) || inexact_operand(r, x.args[1]))))
    var lit : CirExpr?
    if (copysign) {
        a.neg = b.neg
        lit = c_float_node(r, a, x.t)
    } else {
        let c = c_float_compared(a, b)
        let truth = (name == "__builtin_isgreater" ? c == 1 : name == "__builtin_isgreaterequal" ? c == 1 || c == 0
            : name == "__builtin_isless" ? c == -1 : name == "__builtin_islessequal" ? c == -1 || c == 0
            : name == "__builtin_islessgreater" ? c == -1 || c == 1 : c == 2)
        lit = new CirExpr(e = "int_lit", t = x.t, v = truth ? "1" : "0")
    }
    delete_expr(x)
    return lit
}

// the value of floating operand `x` as clang's evaluator folds it into `v`: `c_fold_float`'s, but a
// NaN read past the negations `c_nan_signed` adds for das's run time outside constrained floating
// point (clang's own NaN of an invalid operation is positive), and an operation of a NaN operand
// that operand, the left one first; false where it does not fold
def private clang_fold(var r : CIr; x : CirExpr?; var v : CFloatValue&) : bool {
    return false if (!c_fold_float(r, x, v))
    return true if (!v.nan)
    var a, b : CFloatValue
    if (x.e == "un" && x.op == "neg" && x.a != null && x.a.e == "bin" && !c_fp_constrained(r) && c_fold_float(r, x.a.a, a) && !a.nan && c_fold_float(r, x.a.b, b) && !b.nan) {
        // the negation `c_nan_signed` added to an invalid operation of numbers
        return c_fold_float(r, x.a, v)
    } elif (x.e == "un" && (x.op == "neg" || x.op == "plus") && clang_fold(r, x.a, a)) {
        return settled(v, x.op == "neg" ? c_float_negated(a) : clone_to_move(a))
    } elif (x.e == "cast" && clang_fold(r, x.a, a) && a.nan) {
        v.neg = a.neg
    } elif (x.e == "bin" && clang_fold(r, x.a, a) && a.nan) {
        return settled(v, clone_to_move(a))
    } elif (x.e == "bin" && clang_fold(r, x.b, b) && b.nan) {
        return settled(v, clone_to_move(b))
    }
    return true
}

// whether floating operand `x` folds to other values rounded upward and downward: an inexact one,
// which clang's evaluator does not fold under `FENV_ACCESS ON`
def private inexact_operand(var r : CIr; x : CirExpr?) : bool {
    let fp = r.fp
    var up, down : CFloatValue
    r.fp.round = PpFpRound.upward
    let folds_up = c_fold_float(r, x, up)
    r.fp.round = PpFpRound.downward
    let folds_down = c_fold_float(r, x, down)
    r.fp = fp
    return !folds_up || !folds_down || up.nan != down.nan || (!up.nan && (c_float_compared(up, down) != 0 || up.neg != down.neg))
}

// false with the error set when call `x` of builtin `name` breaks a check clang makes of its
// operands itself: `__builtin_signbit` and the classifications take one floating value; a quiet comparison two arithmetic
// values, converted to their common type, which is floating; the overflow builtins two integers
// and a pointer to a non-const integer; `__builtin_va_start` two operands in a function taking `...`
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-builtins")]
def private builtin_operands(var r : CIr; p : CParser; name : string; var x : CirExpr?; tok : int) : bool {
    let n = length(x.args)
    var ok = true
    if (key_exists(FLOAT_CLASSIFIERS, name)) {
        ok = n == 1 && is_float(r, x.args[0].t)
    } elif (key_exists(QUIET_COMPARES, name)) {
        // the usual arithmetic conversions of the two, whose common type is floating
        ok = n == 2 && is_arith(r, x.args[0].t) && is_arith(r, x.args[1].t)
        if (ok) {
            var a = x.args[0]
            var b = x.args[1]
            ok = is_float(r, c_arith(r, a, b))
            x.args[0] = a
            x.args[1] = b
        }
    } elif (name == "__builtin_va_start") {
        ok = n == 2 && r.fn_variadic
    } elif (ends_with(name, "_overflow")) {
        ok = n == 3 && is_int(r, x.args[0].t) && is_int(r, x.args[1].t) && is_ptr(r, x.args[2].t)
        if (ok) {
            let to = r.pool[x.args[2].t].to
            ok = is_int(r, to) && (r.quals[to] & C_CONST) == 0
        }
    }
    if (!ok) {
        c_reject(r, p, tok, "a call of '{name}' with operands clang rejects")
    }
    return ok
}

// argument `a` of a `va_list` builtin in a slot of pool type `slot` (-1 past the lists, where
// `va_start`'s last named parameter stands as written): linux's list decays to the slot's pointer;
// msvc's builtins take the list by reference, so it stands as written, and clang rejects a const
// one, one of another type and a value no object holds; null with the error set for those
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-va")]
def private va_list_argument(var r : CIr; p : CParser; var a : CirExpr?; slot, tok : int) : CirExpr? {
    return a if (slot < 0)
    if (!is_msvc(r.tu.target)) {
        return c_assigned(r, p, a, slot, tok)
    } elif (unq(r, a.t) != unq(r, slot) || !is_lvalue(a)) {
        delete_expr(a)
        c_reject(r, p, tok, "a `va_list` builtin's argument of other than a `va_list` object")
        return null
    } elif ((r.quals[a.t] & C_CONST) != 0) {
        delete_expr(a)
        c_reject(r, p, tok, "a `va_list` builtin's argument of a const `va_list`")
        return null
    }
    return a
}

// unqualified pool type `t`, an enum's the integer type it is compatible with
def private integer_of(var r : CIr; t : int) : int => r.pool[t].k == "enum" ? c_builtin(r, r.pool[t].is_signed ? "int" : "unsigned int") : t

// whether pool type `e` is an enum and `i` the integer type it is compatible with (C11 6.7.2.2p4):
// a pointer to each is one composite pointer type, the integer's, as clang merges them
[arch(at="ARCHITECTURE_RECORDS.md#c-records-enums")]
def private enum_of_int(var r : CIr; e, i : int) : bool {
    let ue = unq(r, e)
    return r.pool[ue].k == "enum" && unq(r, i) == c_builtin(r, r.pool[ue].is_signed ? "int" : "unsigned int")
}

// the conditional `c ? a : b` at token `tok` (C11 6.5.15): the condition promoted, arithmetic arms
// by the usual arithmetic conversions, one `void` arm making the other promoted and cast to `void`
// (GNU's extension), a null pointer constant arm converted to the other arm's pointer type, a
// `void *` arm taking the other, two other pointers both made `void *`
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-operands")]
def private conditional(var r : CIr; p : CParser; var c, a, b : CirExpr?; tok : int) : CirExpr? {
    c = c_promote(r, c)
    let a_null = c_is_null(r, a)
    let b_null = c_is_null(r, b)
    var t = -1
    if (is_arith(r, a.t) && is_arith(r, b.t)) {
        t = c_arith(r, a, b)
    } else {
        a = c_rvalue(r, a)
        b = c_rvalue(r, b)
        if (kind_of(r, a.t) == "void" && kind_of(r, b.t) == "void") {
            t = a.t
        } elif (kind_of(r, a.t) == "void" || kind_of(r, b.t) == "void") {
            t = c_builtin(r, "void")
            a = c_implicit(r, c_promote(r, a), t, "ToVoid")
            b = c_implicit(r, c_promote(r, b), t, "ToVoid")
        } elif (is_ptr(r, a.t) && b_null) {
            t = a.t
            b = c_implicit(r, b, t, "NullToPointer")
        } elif (is_ptr(r, b.t) && a_null) {
            t = b.t
            a = c_implicit(r, a, t, "NullToPointer")
        } elif (is_ptr(r, a.t) && is_ptr(r, b.t)) {
            t = c_same_type(r, a.t, b.t) ? a.t : pointer_arms(r, p, a, b, tok)
            return null if (t == -2)
        }
    }
    if (t < 0) {
        c_refuse(r, p, tok, "a conditional of these arms")
        return null
    }
    return new CirExpr(e = "cond", t = t, c = c, a = a, b = b)
}

// the type of `?:` arms `a` and `b`, two pointers of different types (C11 6.5.15p6), its pointee
// qualified by both pointees' own qualifiers: a pointer to `void` when one arm points at `void`, the
// other arm converted to it (`NoOp` from a pointer to `void`); to compatible types, their composite,
// an arm of another type converted to it; to incompatible ones `void *`, both converted, as clang
// does; -2 with the error set where one points at a function with no parameter, as the pool cannot
// tell `()` from `(void)` there
def private pointer_arms(var r : CIr; p : CParser; var a, b : CirExpr?&; tok : int) : int {
    let quals = r.quals[r.pool[a.t].to] | r.quals[r.pool[b.t].to]
    let ta = unq(r, r.pool[a.t].to)
    let tb = unq(r, r.pool[b.t].to)
    var t = -1
    if (kind_of(r, ta) == "void" || kind_of(r, tb) == "void") {
        t = c_pointer(r, c_qualified(r, c_builtin(r, "void"), quals))
        a = c_implicit(r, a, t, kind_of(r, ta) == "void" ? "NoOp" : "BitCast")
        b = c_implicit(r, b, t, kind_of(r, tb) == "void" ? "NoOp" : "BitCast")
        return t
    }
    for (pointee in fixed_array(ta, tb)) {
        if (kind_of(r, pointee) == "func" && empty(r.pool[pointee].params) && !r.pool[pointee].variadic) {
            c_refuse(r, p, tok, "a conditional of function pointers one of which takes no parameter", " (whether it has a prototype is not in its type)")
            return -2
        }
    }
    let composite = c_composite(r, ta, tb)
    t = composite < 0 ? c_pointer(r, c_builtin(r, "void")) : c_pointer(r, c_qualified(r, composite, quals))
    a = c_implicit(r, a, t, "BitCast")
    b = c_implicit(r, b, t, "BitCast")
    return t
}

// a unary operator `k` over `a` at token `tok` (C11 6.5.3): `-` and `+` promote an arithmetic
// operand, `~` an integer one, any other operand invalid C; `!` reads,
// `&` takes the address, `*` reads the pointer, `++` and `--` keep the operand
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-operands")]
def private unary(var r : CIr; p : CParser; k : int; var a : CirExpr?; post : bool; tok : int) : CirExpr? {
    if (k == int(CTok.INC) || k == int(CTok.DEC)) {
        let op = k == int(CTok.INC) ? (post ? "postinc" : "preinc") : (post ? "postdec" : "predec")
        return new CirExpr(e = "un", t = unq(r, a.t), op = op, a = a)
    } elif (k == '&') {
        c_literal_escapes(r, a)
        return new CirExpr(e = "un", t = c_pointer(r, a.t), op = "addr", a = a)
    } elif (k == '*') {
        // the pointee as the pointer's declared type writes it, its typedef name kept (a `typeof` reads it)
        let written = kind_of(r, a.t) == "ptr" ? a.t : -1
        a = c_rvalue(r, a)
        if (!is_ptr(r, a.t)) {
            c_refuse(r, p, tok, "a dereference of a value that is no pointer")
            return null
        }
        var x = new CirExpr(e = "un", t = r.pool[written >= 0 ? written : a.t].to, op = "deref", a = a)
        x.vol = is_volatile(r, x.t)
        return x
    } elif (k == '!') {
        a = c_rvalue(r, a)
        return new CirExpr(e = "un", t = int_t(r), op = "not", a = a)
    }
    a = c_promote(r, a)
    if (k == '~' ? !is_int(r, a.t) : !is_arith(r, a.t)) {
        c_reject(r, p, tok, "this operator on an operand of this type")
        return null
    }
    return new CirExpr(e = "un", t = a.t, op = k == '-' ? "neg" : k == '+' ? "plus" : "bnot", a = a)
}

// an assignment `k` of `b` to `a` (C11 6.5.16): plain, the right operand converted to the left's
// type; compound, the right operand converted to the computation type, a shift's and a pointer's
// promoted alone
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-slots")]
def private assignment(var r : CIr; p : CParser; k : int; var a, b : CirExpr?; tok : int) : CirExpr? {
    let op = assign_op(k)
    let t = unq_value(r, a.t)
    if (empty(op)) {
        b = c_assigned(r, p, b, t, tok)
        return null if (b == null)
    } elif (op == "shl" || op == "shr" || is_ptr(r, t)) {
        b = c_promote(r, b)
    } else {
        b = c_promote(r, b)
        let lhs = is_int(r, t) ? promoted(r, a, t) : t
        let common = common_type(r, lhs, b.t)
        b = c_implicit(r, b, common, arith_kind(r, b.t, common))
    }
    return new CirExpr(e = "assign", t = t, op = op, a = a, b = b)
}

// the `va_list` builtins and their count of list parameters (`__builtin_va_start` takes the last
// named parameter after its list)
let private VA_BUILTINS <- {"__builtin_va_start" => 1, "__builtin_va_end" => 1, "__builtin_va_copy" => 2}

// identifier `sym` spelled `name` bound to its `VA_BUILTINS` builtin when it names one and no
// declaration binds it: the list's type is the dialect's `va_list`, a pointer to linux's array of
// one record
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-va")]
def private va_builtin_bound(var r : CIr; sym : int; name : string) {
    let va_count = VA_BUILTINS?[name] ?? -1
    return if (va_count < 0 || (r.ids?[sym] ?? CId(t = -1, old_style = -1)).builtin)
    let va = c_va_builtin(r)
    let list = r.pool[unq(r, va)].k == "array" ? c_pointer(r, r.pool[unq(r, va)].elem) : va
    var inscope params <- [for (_ in range(va_count)); list]
    let proto = c_function(r, c_builtin(r, "void"), params, name == "__builtin_va_start")
    r.ids[sym] = CId(t = proto, is_function = true, proto = true, old_style = -1, builtin = true, va_builtin = true)
}

// the value of C library function `sym` (`id`) the unit redeclares with another integer result,
// taken at token `tok`: a static wrapper of the declared type, `<name>__fn` free among the file-scope
// names, made once at the first value and appended to the unit's declarations there, whose body
// returns the library's result converted as a call converts it, as Dumper A writes it; false with
// the error set for a redeclaration without a prototype, which Dumper A refuses
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-library")]
def private library_wrapped(var r : CIr; var p : CParser; sym : int; id : CId; tok : int) : bool {
    let name = c_symbol_text(p.unit, sym)
    if (key_exists(r.library_unprototyped, sym)) {
        c_refuse(r, p, tok, "the value of '{name}', declared without a prototype and with another result than the C library's,")
        return false
    }
    return true if (key_exists(r.library_wrappers, sym))
    let place = p.unit.toks[tok]
    let at = CirLoc(file = c_file_name(p.unit, place.read_file), line = place.read_line, col = place.col)
    let c_name = free_name(r.file_scope_names, "{name}__fn")
    let wrapper = "{r.tu_prefix}__{c_name}"
    r.library_wrappers[sym] = wrapper
    let ret = r.pool[unq(r, id.t)].ret
    var inscope params := r.pool[unq(r, id.t)].params
    var fn = new CirDecl(k = "func", name = wrapper, c_name = c_name, t = c_types_use(r, id.t), is_static = true, loc = at)
    var call = new CirExpr(e = "call", t = r.library_results[sym], fn = new CirExpr(e = "ref", t = id.t, name = empty(id.name) ? name : id.name))
    fn.params |> reserve(length(params))
    call.args |> reserve(length(params))
    for (idx, q in count(), params) {
        fn.params |> push(CirParam(name = "a{idx}", t = c_types_use(r, q)))
        call.args |> push(new CirExpr(e = "ref", t = q, name = "a{idx}"))
    }
    var result = new CirExpr(e = "cast", t = ret, cast_kind = "IntegralCast", a = call)
    c_exprs_use(r, result)
    var body = new CirStmt(s = "compound", loc = at)
    body.body |> push(new CirStmt(s = "return", loc = at, e = result))
    fn.body = body
    r.tu.decls |> push(fn)
    return true
}

// the C-IR name a reference to `sym` (`id`, spelled `name`) writes: a library function's wrapper
// for its value (`library_wrapped`), else the name it is bound to
def private referenced_name(r : CIr; sym : int; id : CId; name : string; callee : bool) : string {
    let own = empty(id.name) ? name : id.name
    return !callee && key_exists(r.library_results, sym) ? r.library_wrappers?[sym] ?? own : own
}

// a call of `sym`, named at token `tok`, that no declaration in scope binds, `undeclared` when the
// unit declares it nowhere, or a C library function only after the call (else a libc header of its
// name may, after an own header): where clang's
// `-Wimplicit-function-declaration` is an error at the name, clang's error, a C library function
// clang knows given with its type, or the own header's refusal; elsewhere a C library function
// clang knows bound to its type for the rest of the unit, as clang's implicit declaration is, and
// any other name refused; true when bound
[arch(at="ARCHITECTURE_CLANG_ERRORS.md#c-exprs-implicit-call")]
def private implicit_declaration(var r : CIr; var p : CParser; sym, tok : int; undeclared : bool) : bool {
    let name = c_symbol_text(p.unit, sym)
    let lib = key_exists(r.pending, sym) ? -1 : c_library_function(r, p, sym)
    let what = lib >= 0 ? "library function '{name}' with type {c_library_type_text(r, name)}" : "function '{name}'"
    if (undeclared && c_clang_warning_error(r, p.unit, IMPLICIT_CALL, tok, "call to undeclared {what}; ISO C99 and later do not support implicit function declarations")) {
        return false
    } elif (!undeclared && c_warning_state(p.unit, IMPLICIT_CALL, tok, CDiagState.error) == CDiagState.error) {
        c_refuse(r, p, tok, "the identifier '{name}', which no own header declares,")
        return false
    } elif (lib >= 0) {
        // clang's implicit declaration of a library function is the unit's, past every block: no
        // undo; it has external linkage, so a later `static` one is refused as after a declaration
        r.ids[sym] = CId(t = lib, is_function = true, proto = true, old_style = -1)
        r.external_names |> insert(name)
        return true
    }
    c_refuse(r, p, tok, "a call of '{name}', which clang declares implicitly as 'int ()' here,")
    return false
}

let private IMPLICIT_CALL = "implicit-function-declaration"

// a reference to identifier `sym` at token `tok`: the variable or function it names, its declared
// type; a builtin of `BUILTIN_FUNCTIONS` or `VA_BUILTINS`, typed `<builtin fn type>`, only as a `callee`
def private reference(var r : CIr; var p : CParser; sym, tok : int; callee : bool = false) : CirExpr? {
    let name = c_symbol_text(p.unit, sym)
    va_builtin_bound(r, sym, name)
    for (fn in BUILTIN_FUNCTIONS) {
        // a declaration of the name leaves it clang's builtin
        if (fn.name == name && !(r.ids?[sym] ?? CId(t = -1, old_style = -1)).builtin) {
            var inscope params <- [for (x in fn.params); c_builtin_spelled(r, x)]
            let proto = c_function(r, c_builtin_spelled(r, fn.ret), params, fn.variadic)
            r.ids[sym] = CId(t = proto, is_function = true, proto = !fn.custom, old_style = -1, builtin = true, custom = fn.custom)
        }
    }
    // an unbound name the unit declares is one a library declaration left untyped, a `__` one may be
    // a builtin clang knows, and after an own header one the libc header of its name may declare
    // except a C library function clang knows called before the unit declares it, which clang
    // declares implicitly at the call as for a name declared nowhere
    let unbound = !starts_with(name, "__") && !key_exists(r.file_scope_names, name)
    let library_call = callee && !unbound && !key_exists(r.ids, sym) && !key_exists(r.pending, sym) && c_library_function(r, p, sym) >= 0
    let undeclared = (unbound || library_call) && !r.library_read || key_exists(r.pending, sym)
    if (!key_exists(r.ids, sym) && (r.attribute_argument || undeclared && !callee)) {
        c_clang_error(r, c_where(p.unit, tok), "use of undeclared identifier '{name}'")
        return null
    } elif (!key_exists(r.ids, sym) && callee && (undeclared || unbound || library_call) && !implicit_declaration(r, p, sym, tok, undeclared)) {
        return null
    } elif (!key_exists(r.ids, sym) && unbound) {
        c_refuse(r, p, tok, "the identifier '{name}', which no own header declares,")
        return null
    } elif (!key_exists(r.ids, sym)) {
        c_refuse(r, p, tok, "the identifier '{c_symbol_text(p.unit, sym)}', which names no variable or function the builder knows,")
        return null
    }
    let id = r.ids?[sym] ?? CId()
    // the declaration the name resolves to: a block's automatic or `static` object, or an enumerator, shadows a file-scope mark
    let in_block = id.automatic || key_exists(r.hoisted_names, id.name)
    if (!r.in_unavailable && id.enum_t < 0 && (in_block ? key_exists(r.unavailable_locals, sym) : key_exists(r.unavailable, sym))) {
        let message = in_block ? r.unavailable_locals?[sym] ?? "" : r.unavailable?[sym] ?? ""
        c_clang_error(r, c_where(p.unit, tok), "'{name}' is unavailable{message}")
        return null
    }
    if (id.builtin && !callee) {
        c_refuse(r, p, tok, "the builtin '{name}' other than as a callee")
        return null
    } elif (!callee && tok != r.paren_callee && key_exists(r.library_results, sym) && !library_wrapped(r, p, sym, id, tok)) {
        return null
    } elif (!id.is_function && (starts_with(name, "__start_") || starts_with(name, "__stop_")) && !key_exists(r.defined_names, name)) {
        c_refuse(r, p, tok, "the section bound '{name}', which the linker defines,")
        return null
    } elif (id.enum_t >= 0) {
        return new CirExpr(e = "enum_ref", t = id.t, enum_t = id.enum_t, item = name, trait_v = uint64(id.enum_v))
    }
    var x = new CirExpr(e = "ref", t = id.builtin ? c_builtin_fn_type(r) : id.t, name = referenced_name(r, sym, id, name, callee || tok == r.paren_callee))
    x.vol = is_volatile(r, id.t)
    // what the object is, by the node (two objects in scope can share a C-IR name), set for every
    // node, so one at a freed node's address never reads that node's
    r.no_address_refs[intptr(x)] = id.automatic || id.thread_local
    r.automatic_refs[intptr(x)] = id.automatic
    if (id.aligned_at >= 0 && id.automatic) {
        r.aligned_refs[intptr(x)] = id.aligned_at
    } else {
        r.aligned_refs |> erase(intptr(x))
    }
    if (id.fold_at >= 0) {
        r.ref_folds[intptr(x)] = (at = id.fold_at, name = x.name)
    } else {
        r.ref_folds |> erase(intptr(x))
    }
    if (id.init_at >= 0) {
        r.ref_inits[intptr(x)] = (at = id.init_at, name = x.name)
    } else {
        r.ref_inits |> erase(intptr(x))
    }
    return x
}

// whether token kind `k` is a relational operator: `<`, `>`, `<=` or `>=`
def private is_relational(k : int) : bool => k == '<' || k == '>' || k == int(CTok.LE) || k == int(CTok.GE)

// whether binary node `node` is a relational comparison whose left operand is one, unparenthesized,
// where `-Wparentheses` is an error: clang's error at the outer operator (a macro body's at the
// macro's use), with the error set
[arch(at="ARCHITECTURE_CLANG_ERRORS.md#c-exprs-chained")]
def private chained_comparison(var r : CIr; p : CParser; node : CNodeRec) : bool {
    let left = p.ast.nodes[node.a]
    return false if (!is_relational(node.op) || left.kind != CNode.BINARY || !is_relational(left.op))
    let words = "chained comparison 'X {c_kind_name(left.op)} Y {c_kind_name(node.op)} Z'"
    return c_clang_warning_error(r, p.unit, "parentheses", node.c, "{words} does not behave the same as a mathematical expression")
}

// an operator node `node` (unary, postfix, binary, assignment, conditional) typed, its operands first
def private operator_expr(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    let kind = node.kind
    if (kind == CNode.UNARY || kind == CNode.POSTFIX) {
        var a = c_expr(r, p, node.a)
        return a == null ? null : unary(r, p, node.op, a, kind == CNode.POSTFIX, node.tok)
    } elif (kind == CNode.COND) {
        if (node.b < 0) {
            c_refuse(r, p, node.tok, "GNU's ?: with no middle operand")
            return null
        }
        var c = c_expr(r, p, node.a)
        var a = c == null ? null : c_expr(r, p, node.b)
        var b = a == null ? null : c_expr(r, p, node.c)
        return b == null ? null : conditional(r, p, c, a, b, node.tok)
    }
    var a = c_expr(r, p, node.a)
    var b = a == null ? null : c_expr(r, p, node.b)
    return null if (b == null)
    if (kind == CNode.BINARY && chained_comparison(r, p, node)) {
        delete_expr(a)
        delete_expr(b)
        return null
    }
    if (kind == CNode.ASSIGN) {
        return assignment(r, p, node.op, a, b, node.tok)
    } elif (node.op != ',') {
        return binary(r, p, binary_op(node.op), a, b, node.tok)
    }
    a = c_rvalue(r, a)
    b = c_rvalue(r, b)
    return new CirExpr(e = "comma", t = b.t, a = a, b = b)
}

//! The path of field indices to member `name` of pool record `rec`: its own field, or one an
//! anonymous member makes visible, through that member's record; empty for none.
[arch(at="ARCHITECTURE_RECORDS.md#c-records-access")]
def c_member_path(r : CIr; rec : int; name : string) : array<int> {
    var path : array<int>
    for (f, idx in r.pool[rec].fields, count()) {
        if (f.name == name) {
            path |> push(idx)
            return <- path
        }
    }
    for (f, idx in r.pool[rec].fields, count()) {
        let u = unq(r, f.t)
        if (empty(f.name) && (r.pool[u].k == "struct" || r.pool[u].k == "union")) {
            var inscope inner <- c_member_path(r, u, name)
            if (!empty(inner)) {
                path |> push(idx)
                path |> push_from(inner)
                return <- path
            }
        }
    }
    return <- path
}

// a member access node `node` (`.` or `->`) typed: the record's field, through the anonymous
// members that make it visible, each a `member` node, `arrow` on the first; its type the field's
// with the record's qualifiers
[arch(at="ARCHITECTURE_RECORDS.md#c-records-access")]
def private member_access(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    var base = c_expr(r, p, node.a)
    return null if (base == null || !c_tag_complete(r, p))
    let arrow = node.op == int(CTok.ARROW)
    var rec_t = base.t
    if (arrow) {
        base = c_rvalue(r, base, true)
        rec_t = is_ptr(r, base.t) ? r.pool[base.t].to : -1
    }
    let rec = rec_t < 0 ? -1 : unq(r, rec_t)
    if (rec >= 0 && rec == r.jmp_record) {
        delete_expr(base)
        c_refuse(r, p, node.tok, "a member of glibc's `jmp_buf`", ", which Dumper A holds as an opaque record")
        return null
    }
    if (rec < 0 || (r.pool[rec].k != "struct" && r.pool[rec].k != "union") || !key_exists(r.layouts, rec)) {
        delete_expr(base)
        c_refuse(r, p, node.tok, "a member access of other than a complete struct or union")
        return null
    } elif (c_defined_later(r, rec, node.tok)) {
        delete_expr(base)
        c_reject(r, p, node.tok, "a member access of a struct or union defined only after it")
        return null
    }
    let name = c_symbol_text(p.unit, node.b)
    let path <- c_member_path(r, rec, name)
    if (empty(path)) {
        delete_expr(base)
        c_refuse(r, p, node.tok, "a member '{name}' its record does not have, which")
        return null
    }
    var x = base
    var cur = rec
    var quals = r.quals[rec_t]
    for (idx, i in path, count()) {
        let ft = c_qualified(r, r.pool[cur].fields[idx].t, quals)
        x = new CirExpr(e = "member", t = ft, base = x, field = idx, arrow = arrow && i == 0)
        x.vol = is_volatile(r, ft)
        quals = r.quals[ft]
        cur = unq(r, ft)
    }
    return x
}

// a subscript node `node` typed: both operands values, the pointer one's target its type
def private subscript(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    var base = c_expr(r, p, node.a)
    var i = base == null ? null : c_expr(r, p, node.b)
    return null if (i == null)
    base = c_rvalue(r, base, true)
    i = c_rvalue(r, i, true)
    let ptr = is_ptr(r, base.t) ? base.t : i.t
    if (!is_ptr(r, ptr)) {
        c_refuse(r, p, node.tok, "a subscript of a value that is no pointer")
        return null
    } elif (!is_int(r, is_ptr(r, base.t) ? i.t : base.t)) {
        // clang reports it at the `[`, the token after the left operand's last
        c_clang_error(r, c_where(p.unit, p.ast.nodes[node.a].last + 1), "array subscript is not an integer")
        return null
    }
    // the pointer operand is the base, the right one with the index marked written first when the
    // left one is no pointer, as Dumper A takes them
    let i_first = !is_ptr(r, base.t)
    if (i_first) {
        var left = base
        base = i
        i = left
    }
    var x = new CirExpr(e = "index", t = r.pool[ptr].to, base = base, i = i, i_first = i_first)
    x.vol = is_volatile(r, x.t)
    return x
}

// an explicit cast node `node` typed: its operand a value, the kind by the two types
def private explicit_cast(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    // probe: clang takes a cast to a variably modified type in a static initializer unfolded
    let site = c_size_site(r, r.size_site == CSizeSite.STATIC_INIT ? CSizeSite.TAKES_VLA : r.size_site, r.size_site_tok)
    let to = c_type_name_type(r, p, node.a)
    c_size_site_leave(r, site)
    var a = to < 0 ? null : c_expr(r, p, node.b)
    return null if (a == null)
    a = c_rvalue(r, a)
    let ck = explicit_kind(r, a, to)
    if (empty(ck)) {
        c_refuse(r, p, node.tok, "this cast")
        return null
    }
    var x = cast_node(a, unq(r, to), ck, true)
    r.cast_types[intptr(x)] = unq_written(r, to)
    return x
}

// a cast, a `sizeof` or a compound literal: node `node` (at `n`) typed
def private type_name_expr(var r : CIr; var p : CParser; node : CNodeRec; n : int) : CirExpr? {
    if (node.kind == CNode.CAST) {
        return explicit_cast(r, p, node)
    } elif (node.kind == CNode.SIZEOF_TYPE) {
        let of_t = c_type_name_type(r, p, node.a)
        return of_t < 0 ? null : sizeof_node(r, p, of_t, null, node.tok)
    } elif (node.kind == CNode.SIZEOF_EXPR) {
        r.unevaluated++
        var a = c_expr(r, p, node.a)
        r.unevaluated--
        return a == null ? null : sizeof_node(r, p, a.t, a, node.tok)
    }
    return invoke(r.compound_literal, r, p, n)
}

// `__func__`, `__FUNCTION__` or `__PRETTY_FUNCTION__` at node `node`: clang's predefined array of
// the enclosing function's C name or of its signature as clang prints it (`pretty_signature`),
// typed `const char[N]`; outside a function the empty array, as clang has it
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-func-name")]
def private function_name(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    var text = ""
    if (!empty(r.id_marks) && r.fn_def >= 0) {
        text = c_spelling(p.unit, node.a) == "__PRETTY_FUNCTION__" ? pretty_signature(r, p) : r.fn_name
        if (empty(text)) {
            c_refuse(r, p, node.tok, "'__PRETTY_FUNCTION__' of a function whose signature spells `typeof`, a function type or a record body",
                     ", the pool keeping no `typeof` text, no prototype flag and no record body's place")
            return null
        }
    }
    var x = new CirExpr(e = "str_lit")
    peek_data(text) $(bytes) {
        for (ch in bytes) {
            x.bytes |> push(ch)
        }
    }
    x.bytes |> push(0u8)
    x.t = c_array(r, c_qualified(r, c_builtin(r, "char"), C_CONST), length(x.bytes))
    return x
}

// the signature of the function being read as clang's `__PRETTY_FUNCTION__` prints it: its result
// type around its C name and parameter types, typedef names as written; "" where the definition's
// tokens before its body spell what the pool does not print as clang does (`typed_unprinted`) or a
// part is a function type, whose prototype the pool does not keep
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-func-name")]
def private pretty_signature(var r : CIr; var p : CParser) : string {
    let n = p.ast.nodes[r.fn_def]
    for (t in range(n.tok, p.ast.nodes[n.d].tok)) {
        return "" if (typed_unprinted(p.unit.toks[t]))
    }
    let f = c_name_function(p.ast, p.ast.nodes[n.b].a)
    assume fn = r.pool[r.fn_type]
    var params = ""
    if (p.ast.nodes[f].op == 2 || p.ast.nodes[f].op == 0 && p.ast.nodes[f].b < 0) {
        params = ""
    } elif (empty(fn.params) && !fn.variadic) {
        params = "void"
    } else {
        params = join([for (q, i in fn.params, count()); c_type_print(r, p, declared_as(r, q, i), "")], ", ")
        params += fn.variadic ? (empty(fn.params) ? "..." : ", ...") : ""
    }
    let text = c_type_print(r, p, fn.ret, "{r.fn_name}({params})")
    return find(text, "?") >= 0 ? "" : text
}

// whether token `tok` of a signature spells what the printer does not print as clang does: `typeof`,
// whose text the pool does not keep, or a record body, which clang prints by its place
def private typed_unprinted(tok : CToken) : bool => tok.kind == int(CTok.TYPEOF) || tok.kind == int(CTok.LBRACE)

// parameter `i` of pool type `q` as declared: the declared type itself where it is no array or
// function (its typedef names and qualifiers as written), else `q` with the declaration's
// qualifiers, which clang prints
def private declared_as(var r : CIr; q, i : int) : int {
    let declared = i < length(r.fn_params) ? r.fn_params[i] : -1
    return q if (declared < 0)
    let k = r.pool[declared].k
    return k == "array" || k == "func" ? c_qualified(r, q, r.quals[declared]) : declared
}

// the typedef name pool type `t` is printed by: its own, or the one a qualified entry is written
// over; -1 for none
def private printed_name(r : CIr; t : int) : int {
    return r.sugar_of[r.spelled_over[t]] if (r.spelled_over[t] >= 0)
    let base = printed_base(r, t)
    return r.sugar_of[base] >= 0 ? r.sugar_of[base] : -1
}

// the entry pool type `t` is written over: a qualified entry's base, else `t`
def private printed_base(r : CIr; t : int) : int => r.sugar_of[t] == -1 && r.written[t] >= 0 ? r.written[t] : t

// the qualifiers written over pool type `t`'s spelling, its base `base`: `spelled_quals` where it has
// them, a qualified entry's own less its base's, none for a typedef entry, whose target's they are
def private written_quals(r : CIr; t, base : int) : int {
    if (r.spelled_over[t] >= 0) {
        return r.spelled_quals[t]
    } elif (base != t) {
        return r.quals[t] & ~r.quals[base]
    }
    return r.sugar_of[t] == -1 ? r.quals[t] : 0
}

//! Pool type `t` declaring `inner` as clang's type printer writes it: a typedef name by its name
//! after the qualifiers written over it, msvc's `va_list` entry as `__builtin_va_list` and linux's
//! record as `struct __va_list_tag`, `void` by its keyword (the pool's entry spells none), qualifiers
//! first, a pointer's `*` and an array's `[N]` around `inner`, parenthesised where the next part binds
//! tighter; `?` in the text for a function type
[arch(at="ARCHITECTURE_TYPES_SUGAR.md#c-types-print")]
def c_type_print(r : CIr; var p : CParser; t : int; inner : string) : string {
    let over = r.spelled_over[t]
    let base = over >= 0 ? over : printed_base(r, t)
    let q = written_quals(r, t, base)
    let words <- [for (w in [(C_CONST, "const"), (C_VOLATILE, "volatile"), (C_RESTRICT, "restrict")]); w._1; where(q & w._0) != 0]
    let quals = join(words, " ")
    let name = over >= 0 ? r.sugar_of[over] : printed_name(r, t)
    let va = r.sugar_of[base] == C_SUGAR_VA_LIST
    assume ty = r.pool[t]
    let plain = name < 0 && !va
    if (plain && ty.k == "ptr") {
        let gap = !empty(quals) && !empty(inner) ? " " : ""
        let star = "*{quals}{gap}{inner}"
        let to = r.pool[r.unqualified[ty.to]].k
        let bound = printed_name(r, ty.to) < 0 && (to == "array" || to == "func")
        return c_type_print(r, p, ty.to, bound ? "({star})" : star)
    } elif (plain && ty.k == "array") {
        let count = ty.count > 0 ? "{ty.count}" : ""
        return c_type_print(r, p, ty.elem, "{inner}[{count}]")
    } elif (plain && ty.k == "func") {
        return "?"
    }
    let tagged = ty.k == "struct" || ty.k == "union" || ty.k == "enum"
    let va_tag = tagged && r.unqualified[t] == r.va_record
    let spell = name >= 0 ? c_symbol_text(p.unit, name) : va ? "__builtin_va_list" : va_tag ? "struct __va_list_tag" : tagged ? "{ty.k} {ty.name}" : ty.k == "void" ? "void" : ty.spell
    let spelled = empty(quals) ? spell : "{quals} {spell}"
    return empty(inner) ? spelled : "{spelled} {inner}"
}

let private CHOOSE_EXPR = "__builtin_choose_expr"

// `__builtin_choose_expr(c, a, b)` of call node `node`: the operand the integer constant `c`
// chooses, as Dumper A writes clang's choice; the other operand typed, as clang checks it, and
// dropped
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-builtins")]
def private choose_expr(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    let c = node.b
    let a = c >= 0 ? p.ast.nodes[c].next : -1
    let b = a >= 0 ? p.ast.nodes[a].next : -1
    if (b < 0 || p.ast.nodes[b].next >= 0) {
        c_reject(r, p, node.tok, "a `__builtin_choose_expr` of other than three operands")
        return null
    }
    var v = 0l
    if (!c_fold_node(r, p, c, v)) {
        c_refuse(r, p, node.tok, "a `__builtin_choose_expr` whose condition the builder cannot fold")
        return null
    }
    var other = c_expr(r, p, v != 0l ? b : a)
    return null if (other == null)
    delete_expr(other)
    return c_expr(r, p, v != 0l ? a : b)
}

// call node `node` (at `n`): `__builtin_constant_p` its constant form, `__builtin_choose_expr` its
// chosen operand, else its callee, a name read as a callee, then the call
def private call_expr(var r : CIr; var p : CParser; node : CNodeRec; n : int) : CirExpr? {
    let callee = p.ast.nodes[node.a]
    let spelled = callee.kind == CNode.IDENT ? c_symbol_text(p.unit, callee.a) : ""
    if (spelled == CONSTANT_P && !key_exists(r.ids, callee.a)) {
        return invoke(r.constant_expr, r, p, n)
    } elif (spelled == CHOOSE_EXPR && !key_exists(r.ids, callee.a)) {
        return choose_expr(r, p, node)
    }
    // a parenthesized name calls what the name binds, as clang reads `(f)(1)`: a library function
    // redeclared with another result is called, not its value's wrapper, as Dumper A writes it
    var named = node.a
    while (p.ast.nodes[named].kind == CNode.PAREN) {
        named = p.ast.nodes[named].a
    }
    var fn : CirExpr?
    if (callee.kind == CNode.IDENT) {
        fn = reference(r, p, callee.a, callee.tok, true)
        c_macros_leaf(r, p, node.a, fn)
    } else {
        let outer = r.paren_callee
        r.paren_callee = p.ast.nodes[named].kind == CNode.IDENT ? p.ast.nodes[named].tok : -1
        fn = c_expr(r, p, node.a)
        r.paren_callee = outer
    }
    return fn == null ? null : call(r, p, fn, node.b, node.tok, p.ast.nodes[named].kind == CNode.IDENT ? p.ast.nodes[named].a : -1)
}

// a one-byte `#embed` in an initializer list: clang's `unsigned char` literal of the byte
[arch(at="ARCHITECTURE_INITS.md#c-inits-embed")]
def private embed_byte(var r : CIr; var p : CParser; tok : int) : CirExpr? {
    var x = int_literal(r, p, tok)
    if (x != null) {
        x.t = c_builtin(r, "unsigned char")
    }
    return x
}

//! An expression or initializer list a prefix's end closes (`CParser.open_nodes`): its operands, or
//! its items' values, built for the errors clang's Sema raised in them, then refused, as clang read
//! no more of it before the unit's first error.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-first-error")]
def c_cut_short(var r : CIr; var p : CParser; n : int) : CirExpr? {
    let node = p.ast.nodes[n]
    let list = node.kind == CNode.INIT_LIST
    var operands : array<int>
    if (!list) {
        operands |> push(node.a)
        operands |> push(node.kind == CNode.INDEX ? node.b : -1)
    }
    var at = list ? node.a : node.kind == CNode.CALL ? node.b : -1
    while (at >= 0) {
        operands |> push(list ? p.ast.nodes[at].b : at)
        at = p.ast.nodes[at].next
    }
    for (x in operands) {
        break if (!empty(r.err))
        if (x >= 0 && p.ast.nodes[x].kind == CNode.INIT_LIST) {
            c_cut_short(r, p, x)
        } elif (x >= 0) {
            c_expr(r, p, x)
        }
    }
    c_refuse(r, p, node.tok, "an expression the unit's first error cuts short")
    return null
}

// `va_arg(list, T)` of node `node`, Dumper A's `va_arg`: typed `T`, `arg_t` `T`, the list decayed
// (or read, a pointer parameter's) under linux, as written under msvc; null with the error set for
// a list of another type
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-va")]
def private va_arg(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    var list = c_expr(r, p, node.a)
    let t = list == null ? -1 : c_type_name_type(r, p, node.b)
    if (t < 0) {
        delete_expr(list)
        return null
    }
    let va = r.va_record
    if (!is_msvc(r.tu.target)) {
        list = c_rvalue(r, list)
    }
    let listed = unq(r, list.t)
    // msvc's list is a `char *` object; linux's decays, or a parameter holds the pointer
    let fits = va >= 0 && (is_msvc(r.tu.target) ? listed == unq(r, r.va_sugar) : is_ptr(r, listed) && unq(r, r.pool[listed].to) == va)
    // msvc's `va_arg` assigns its list, any `char *` object: clang rejects one it cannot assign at
    // the `va_arg`, another type at the list
    let msvc_error = va < 0 || !is_msvc(r.tu.target) ? "" : !is_lvalue(list) ? "a `va_arg` of a list that is not assignable" : (r.quals[list.t] & C_CONST) != 0 ? "a `va_arg` of a const `va_list`" : !fits ? "a `va_arg` of other than a `va_list`" : ""
    if (!empty(msvc_error)) {
        let at = fits || !is_lvalue(list) ? node.tok : p.ast.nodes[node.a].tok
        delete_expr(list)
        c_reject(r, p, at, msvc_error)
        return null
    } elif (!fits) {
        delete_expr(list)
        c_refuse(r, p, node.tok, "a `va_arg` of other than a `va_list`")
        return null
    }
    if (kind_of(r, t) == "void") {
        delete_expr(list)
        c_reject(r, p, node.tok, "a `va_arg` of `void`")
        return null
    }
    return new CirExpr(e = "va_arg", t = unq(r, t), list = list, arg_t = unq(r, t))
}

//! The C-IR expression of parser expression node `n`, typed by pool types, with no conversion at
//! its top, and the macro fields the expansion record gives it (`c_macros.das`); null with the
//! error set at the first construct not typed yet.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-nodes")]
def c_expr(var r : CIr; var p : CParser; n : int) : CirExpr? {
    c_macros_enter(r, p, n)
    var x = expr_node(r, p, n)
    c_macros_leave(r)
    c_macros_expr(r, p, n, x)
    let node = p.ast.nodes[n]
    if (x != null) {
        r.expr_starts[intptr(x)] = node.tok
    }
    if (x != null && node.kind != CNode.PAREN && node.kind != CNode.EXTENSION) {
        let named = node.kind == CNode.BINARY || node.kind == CNode.ASSIGN || node.kind == CNode.POSTFIX || node.kind == CNode.MEMBER
        r.expr_toks[intptr(x)] = named && node.c >= 0 ? node.c : node.tok
    }
    return x
}

// `r.constant_expr` of node `n`, an `_Alignof` of an expression typing its operand `unevaluated`
def private constant_operator(var r : CIr; var p : CParser; n : int; unevaluated : bool) : CirExpr? {
    r.unevaluated += unevaluated ? 1 : 0
    var x = invoke(r.constant_expr, r, p, n)
    r.unevaluated -= unevaluated ? 1 : 0
    return x
}

def private expr_node(var r : CIr; var p : CParser; n : int) : CirExpr? {
    return c_cut_short(r, p, n) if (key_exists(p.open_nodes, n))
    let node = p.ast.nodes[n]
    let kind = node.kind
    if (kind == CNode.INT && node.op == 1) {
        return embed_byte(r, p, node.a)
    } elif (kind == CNode.INT) {
        return int_literal(r, p, node.a)
    } elif (kind == CNode.FLOAT) {
        return float_literal(r, p, node.a)
    } elif (kind == CNode.CHAR) {
        return char_literal(r, p, node.a)
    } elif (kind == CNode.STRING) {
        return c_string_literal(r, p, node.a, node.b)
    } elif (kind == CNode.IDENT) {
        return reference(r, p, node.a, node.tok)
    } elif (kind == CNode.PAREN || kind == CNode.EXTENSION) {
        var inner = c_expr(r, p, node.a)
        if (inner != null && kind == CNode.PAREN) {
            // as Dumper A marks them: the source's own parentheses all, a macro expansion's only
            // around a shift or a bitwise operator
            inner.paren = !p.unit.toks[node.tok].expanded || (inner.e == "bin" && key_exists(PAREN_KEPT_OPS, inner.op))
        }
        return inner
    } elif (kind == CNode.UNARY || kind == CNode.POSTFIX || kind == CNode.BINARY || kind == CNode.ASSIGN || kind == CNode.COND) {
        return operator_expr(r, p, node)
    } elif (kind == CNode.CALL) {
        return call_expr(r, p, node, n)
    } elif (kind == CNode.INDEX) {
        return subscript(r, p, node)
    } elif (kind == CNode.MEMBER) {
        return member_access(r, p, node)
    } elif (kind == CNode.CAST || kind == CNode.SIZEOF_TYPE || kind == CNode.SIZEOF_EXPR || kind == CNode.COMPOUND_LITERAL) {
        return type_name_expr(r, p, node, n)
    } elif (kind == CNode.VA_ARG) {
        return va_arg(r, p, node)
    } elif (kind == CNode.FUNC_NAME) {
        return function_name(r, p, node)
    } elif (kind == CNode.OFFSETOF || kind == CNode.TYPES_COMPATIBLE || kind == CNode.ALIGNOF_TYPE || kind == CNode.ALIGNOF_EXPR) {
        return constant_operator(r, p, n, kind == CNode.ALIGNOF_EXPR)
    }
    if (kind == CNode.STMT_EXPR && !r.in_body) {
        c_clang_error(r, c_where(p.unit, node.tok), "statement expression not allowed at file scope")
        return null
    } elif (kind == CNode.STMT_EXPR && r.statement_value != null) {
        invoke(r.statement_value, r, p, node.a)
    }
    c_refuse(r, p, node.tok, "this expression")
    return null
}

//! Every pool type of expression `x` turned into its table index, in the order Dumper A interns
//! them: a node's type before its operands', left to right; a `sizeof`'s operand type, or its
//! operand expression's types, after its own, the operand then dropped.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-order")]
def c_exprs_use(var r : CIr; var x : CirExpr?) {
    return if (x == null)
    x.t = c_types_use(r, x.t)
    if (x.e == "offsetof") {
        // the offset is the evaluator's alone: Dumper A's node holds the type and the field
        x.of_t = c_types_use(r, x.of_t)
        x.trait_v = 0ul
        return
    }
    if (x.e == "sizeof_v" || x.e == "alignof_v") {
        if (x.a != null) {
            c_exprs_use(r, x.a)
            x.of_t = x.a.t
            delete_expr(x.a)
            x.a = null
        } else {
            x.of_t = c_types_use(r, x.of_t)
        }
        return
    }
    if (x.e == "va_arg") {
        c_exprs_use(r, x.list)
        x.arg_t = x.t
        return
    }
    if (x.e == "call") {
        c_exprs_use(r, x.fn)
        for (arg in x.args) {
            c_exprs_use(r, arg)
        }
        return
    }
    if (x.e == "enum_ref") {
        x.enum_t = c_types_use(r, x.enum_t)
        x.trait_v = 0ul
        return
    }
    if (x.e == "compound_lit") {
        c_exprs_use(r, x.init)
        return
    }
    if (x.e == "init_list") {
        for (item in x.init_items) {
            c_exprs_use(r, item.v)
        }
        return
    }
    c_exprs_use(r, x.c)
    c_exprs_use(r, x.a)
    c_exprs_use(r, x.b)
    // a subscript's operands in the order the source writes them, `i_first`'s index first
    c_exprs_use(r, x.i_first ? x.i : x.base)
    c_exprs_use(r, x.i_first ? x.base : x.i)
}
