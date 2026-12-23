options gen2
options indenting = 4

module fold_probes public

require strings
require daslib/strings_boost
require daslib/fio
require daslib/clargs
require ../../converter/tiers.das
require ../../converter/dumper_a.das

//! The probe generator of the class "constant folding vs clang" (`compare/ARCHITECTURE_FOLDS.md`):
//! kernels along the axes as data, the slice, the C units, the native and dumper answers, the table
//! and the comparison of two tables.

//! An integer type of axis M: its spelling, its limits as C text, its own width and the width it
//! computes in after the promotions.
struct IntType {
    name : string
    max : string
    min : string
    width : int
    bits : int
    signed : bool
}

let INT_TYPES <- [IntType(name = "int", max = "2147483647", min = "(-2147483647 - 1)", width = 32, bits = 32, signed = true),
    IntType(name = "unsigned", max = "4294967295u", min = "0u", width = 32, bits = 32),
    IntType(name = "long", max = "9223372036854775807L", min = "(-9223372036854775807L - 1)", width = 64, bits = 64, signed = true),
    IntType(name = "unsigned long", max = "18446744073709551615ul", min = "0ul", width = 64, bits = 64),
    IntType(name = "long long", max = "9223372036854775807LL", min = "(-9223372036854775807LL - 1)", width = 64, bits = 64, signed = true),
    IntType(name = "unsigned long long", max = "18446744073709551615ull", min = "0ull", width = 64, bits = 64),
    IntType(name = "short", max = "32767", min = "(-32767 - 1)", width = 16, bits = 32, signed = true),
    IntType(name = "unsigned short", max = "65535", min = "0", width = 16, bits = 32),
    IntType(name = "signed char", max = "127", min = "(-127 - 1)", width = 8, bits = 32, signed = true),
    IntType(name = "unsigned char", max = "255", min = "0", width = 8, bits = 32),
    IntType(name = "char", max = "255", min = "0", width = 8, bits = 32),
    IntType(name = "_Bool", max = "1", min = "0", width = 1, bits = 32)]

let FLOAT_TYPES <- ["double", "float", "long double"]

//! A kernel case: its edge leaf of type `leaf_ty`, `W` in it the witness (1 at the leaf's undefined
//! edge), and the kernel around the leaf `@L`; `$T`, `$MAX`, `$MIN`, `$BITS`, `$S`, `$E` and `$F`
//! stand for the type's spelling, limits and promoted width, the source float type, the exponent
//! of the target's bound and that exponent less 53. `fixed` names the one type of a case outside M.
//! Where C leaves the edge undefined, `undefined` is its C11 clause and `undefined_at` the types it
//! is undefined at (`no_reference`); `folds` the site classes and nests where clang's evaluator
//! folds the edge, and `defined_modes` the modes whose static rounding folds the leaf into range.
struct Case {
    name : string
    leaf_ty : string
    leaf : string
    expr : string
    fixed : string
    is_float : bool
    undefined : string
    undefined_at : string
    folds : string
    defined_modes : string
}

let A1_CASES <- [Case(name = "add_in", leaf_ty = "$T", leaf = "($T)(3 + W)", expr = "@L + ($T)4"),
    Case(name = "add_ovf", leaf_ty = "$T", leaf = "($T)($MAX - 1 + W)", expr = "@L + ($T)1"),
    Case(name = "sub_ovf", leaf_ty = "$T", leaf = "($T)($MIN + 1 - W)", expr = "@L - ($T)1"),
    Case(name = "mul_ovf", leaf_ty = "$T", leaf = "($T)($MAX / 2 + W)", expr = "@L * ($T)2"),
    Case(name = "neg_in", leaf_ty = "$T", leaf = "($T)(3 + W)", expr = "-@L"),
    Case(name = "neg_min", leaf_ty = "$T", leaf = "($T)($MIN + 1 - W)", expr = "-@L"),
    Case(name = "div_min", leaf_ty = "$T", leaf = "($T)($MIN + 1 - W)", expr = "@L / ($T)-1", undefined = "6.5.5p6", undefined_at = "full_signed", folds = "initializer constant_p"),
    Case(name = "rem_min", leaf_ty = "$T", leaf = "($T)($MIN + 1 - W)", expr = "@L % ($T)-1", undefined = "6.5.5p6", undefined_at = "full_signed", folds = "initializer constant_p"),
    Case(name = "div_zero", leaf_ty = "$T", leaf = "($T)(1 - W)", expr = "($T)7 / @L", undefined = "6.5.5p5", undefined_at = "every"),
    Case(name = "rem_zero", leaf_ty = "$T", leaf = "($T)(1 - W)", expr = "($T)7 % @L", undefined = "6.5.5p5", undefined_at = "every"),
    Case(name = "shl_neg_count", leaf_ty = "int", leaf = "(0 - W)", expr = "($T)1 << @L", undefined = "6.5.7p3", undefined_at = "every", folds = "initializer bound constant_p"),
    Case(name = "shl_width", leaf_ty = "int", leaf = "($BITS - 1 + W)", expr = "($T)1 << @L", undefined = "6.5.7p3", undefined_at = "every", folds = "initializer bound constant_p"),
    Case(name = "shl_over_width", leaf_ty = "int", leaf = "($BITS - 1 + 9 * W)", expr = "($T)1 << @L", undefined = "6.5.7p3", undefined_at = "every", folds = "initializer bound constant_p"),
    Case(name = "shr_width", leaf_ty = "int", leaf = "($BITS - 1 + W)", expr = "($T)8 >> @L", undefined = "6.5.7p3", undefined_at = "every", folds = "initializer bound constant_p"),
    Case(name = "shl_neg_value", leaf_ty = "$T", leaf = "($T)(0 - W)", expr = "@L << 1"),
    Case(name = "shl_sign_bit", leaf_ty = "$T", leaf = "($T)(1 + W)", expr = "@L << ($BITS - 2)"),
    Case(name = "bit_not", leaf_ty = "$T", leaf = "($T)(5 + W)", expr = "~@L"),
    Case(name = "log_not", leaf_ty = "$T", leaf = "($T)W", expr = "!@L")]

let A3_CASES <- [Case(name = "in_max", leaf_ty = "$S", leaf = "($S)(0x1p$E - 0x1p$F)", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "float_source", folds = "initializer constant_p"),
    Case(name = "at_bound", leaf_ty = "$S", leaf = "($S)0x1p$E", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "not_bool", folds = "initializer constant_p"),
    Case(name = "near_bound", leaf_ty = "$S", leaf = "(($S)0x1p$E - ($S)0x1p-100)", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "not_bool", folds = "initializer constant_p", defined_modes = "downward_file toward_zero_file"),
    Case(name = "neg_half", leaf_ty = "$S", leaf = "($S)-0.5", expr = "($T)@L"),
    Case(name = "neg_one", leaf_ty = "$S", leaf = "($S)-1.0", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "unsigned", folds = "initializer constant_p"),
    Case(name = "neg_one_half", leaf_ty = "$S", leaf = "($S)-1.5", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "unsigned", folds = "initializer constant_p"),
    Case(name = "low_exact", leaf_ty = "$S", leaf = "($S)-0x1p$E", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "unsigned", folds = "initializer constant_p"),
    Case(name = "low_minus_one", leaf_ty = "$S", leaf = "(($S)-0x1p$E - ($S)1.0)", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "unsigned_or_exact", folds = "initializer constant_p"),
    Case(name = "nan_div", leaf_ty = "$S", leaf = "(($S)0.0 / ($S)0.0)", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "not_bool", folds = "initializer constant_p"),
    Case(name = "nan_builtin", leaf_ty = "$S", leaf = "($S)__builtin_nan(\"\")", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "not_bool", folds = "initializer constant_p"),
    Case(name = "inf", leaf_ty = "$S", leaf = "(($S)1.0 / ($S)0.0)", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "not_bool", folds = "initializer constant_p"),
    Case(name = "minus_inf", leaf_ty = "$S", leaf = "(-($S)1.0 / ($S)0.0)", expr = "($T)@L", undefined = "6.3.1.4p1", undefined_at = "not_bool", folds = "initializer constant_p"),
    Case(name = "ll_to_double", leaf_ty = "long long", leaf = "9007199254740993LL", expr = "(double)@L", fixed = "double", is_float = true),
    Case(name = "int_to_float", leaf_ty = "int", leaf = "16777217", expr = "(float)@L", fixed = "float", is_float = true),
    Case(name = "double_to_float", leaf_ty = "double", leaf = "0.1", expr = "(float)@L", fixed = "float", is_float = true)]

//! A value of axis B, C, I or H: C text before the probe's function (`pre`), its head or the code
//! in its body (`text`), after it (`post`); `int_only` where the text needs an integer; a site's
//! class `evaluation`: `constant` where clang evaluates the kernel, `initializer` and `bound` where
//! it does for the kernels whose `folds` name the class, run time else; `undefined` a form holding an
//! undefined operation clang leaves to run time.
struct AxisValue {
    name : string
    pre : string
    text : string
    post : string
    int_only : bool
    evaluation : string
    undefined : bool
}

//! Axis B: `@K` the kernel, `@C` its truth `((@K) > 0)`, `@R` the result's type, `@N` the probe's
//! name, `W` the witness (a branch that tells a fold, which sees 1, from a run, which sees 0).
let SITES <- [AxisValue(name = "if", text = "if (@C) r = 1; else r = 2;"),
    AxisValue(name = "if_plus_witness", text = "if ((@K) + W > 0) r = 1; else r = 2;"),
    AxisValue(name = "value", text = "r = @K;"),
    AxisValue(name = "init_auto", text = "@R a = @K; r = a;"),
    AxisValue(name = "init_list", text = "@R a[2] = \{ @K, 7 \}; r = a[0];", evaluation = "initializer"),
    AxisValue(name = "init_designated", text = "@R a[3] = \{ [2] = @K \}; r = a[2];", evaluation = "initializer"),
    AxisValue(name = "compound_literal", text = "r = ((@R[1])\{ @K \})[0];"),
    AxisValue(name = "while", text = "while (@C && r < 3) r++;"),
    AxisValue(name = "do", text = "do r++; while (@C && r < 3);"),
    AxisValue(name = "for", text = "for (int i = 0; @C && i < 3; i++) r++;"),
    AxisValue(name = "ternary", text = "r = @C ? 1 : 2;"),
    AxisValue(name = "and_left", text = "r = @C && fold_one;"),
    AxisValue(name = "and_right", text = "r = fold_one && @C;"),
    AxisValue(name = "or_left", text = "r = @C || fold_zero;"),
    AxisValue(name = "or_right", text = "r = fold_zero || @C;"),
    AxisValue(name = "not", text = "if (!@C) r = 1; else r = 2;"),
    AxisValue(name = "switch", text = "switch (@C) \{ case 1: r = 1; break; default: r = 2; \}"),
    AxisValue(name = "case_label", text = "r = -1; for (int i = 0; i < 4; i++) switch (i) \{ case (@K) & 3: r = i; break; \}", int_only = true, evaluation = "constant"),
    AxisValue(name = "enumerator", text = "enum \{ E_@N = (int)((@K) & 0xffff) \}; r = E_@N;", int_only = true, evaluation = "constant"),
    AxisValue(name = "array_bound", text = "char b[((@K) & 7) + 1]; r = sizeof b;", int_only = true, evaluation = "bound"),
    AxisValue(name = "static_block", text = "static @R s = @K; r = s;", evaluation = "constant"),
    AxisValue(name = "static_file", pre = "static @R s_@N = @K;", text = "r = s_@N;", evaluation = "constant"),
    AxisValue(name = "static_assert", text = "_Static_assert(@C || 1, \"k\"); r = 1;", evaluation = "constant")]

//! Axis C: the probe function's linkage and emission time, `@F` its name.
let LINKAGES <- [AxisValue(name = "external", text = "void @F(void)"),
    AxisValue(name = "static", text = "static void @F(void)"),
    AxisValue(name = "static_inline", text = "static inline void @F(void)"),
    AxisValue(name = "extern_inline", text = "extern inline void @F(void)"),
    AxisValue(name = "c99_inline_later_extern", text = "inline void @F(void)", post = "extern void @F(void);"),
    AxisValue(name = "used_attribute", text = "__attribute__((used)) static void @F(void)"),
    AxisValue(name = "used_gnu", text = "[[gnu::used]] static void @F(void)"),
    AxisValue(name = "used_earlier_declaration", pre = "static void @F(void) __attribute__((used));", text = "static void @F(void)")]

//! Axis I: the edge leaf's form, `@L` the leaf, `@LT` its type; `text` the leaf, `post` a local.
let FORMS <- [AxisValue(name = "literal", text = "@L"),
    AxisValue(name = "macro", pre = "#define L_@N @L", text = "L_@N"),
    AxisValue(name = "enum_constant", pre = "enum \{ L_@N = @L \};", text = "L_@N", int_only = true),
    AxisValue(name = "const_before", pre = "const @LT L_@N = @L;", text = "L_@N"),
    AxisValue(name = "const_after", pre = "extern const @LT L_@N;", text = "L_@N", post = "const @LT L_@N = @L;"),
    AxisValue(name = "const_local_runtime", text = "l_@N"),
    AxisValue(name = "parens", text = "((@L))"),
    AxisValue(name = "comma", text = "(0, @L)"),
    AxisValue(name = "conditional", text = "(1 ? @L : (@LT)0)"),
    AxisValue(name = "dead_float_to_int", text = "(@L + (0 ? (int)1e100 : 0))"),
    AxisValue(name = "dead_overflow", text = "(@L + (0 ? 2147483647 + 1 : 0))"),
    AxisValue(name = "dead_later", pre = "extern const int L_@N;", text = "(@L + (0 ? L_@N : 0))", post = "const int L_@N = 7;"),
    AxisValue(name = "sizeof_later", pre = "extern const int L_@N;", text = "(@L + (sizeof(L_@N) != sizeof(int)))", post = "const int L_@N = 7;"),
    AxisValue(name = "short_circuit", text = "(@L + (0 && (1 / 0)))"),
    AxisValue(name = "live_float_to_int", text = "(@L + ((1 ? (int)1e100 : 0) & 0))", undefined = true),
    AxisValue(name = "live_overflow", text = "(@L + ((1 ? 2147483647 + 1 : 0) & 0))")]

//! The forms the witness cases take at every condition site and mode: the literal, the later object
//! read, and the `?:` with a dead or live arm, the later object unevaluated, the short circuit.
let ARM_FORMS <- ["literal", "const_after", "dead_float_to_int", "dead_overflow", "dead_later", "sizeof_later", "short_circuit", "live_float_to_int", "live_overflow"]

let CONDITION_SITES <- ["if", "if_plus_witness", "while", "do", "for", "ternary", "and_left", "or_left"]

//! Axis H: `pre` at the unit's top, `text` at the body's start, `post` after the probe functions;
//! the witness `W` is 1 under `none` and `WITNESS` (1 folded upward or downward, 0 at run time) else.
let MODES <- [AxisValue(name = "none"),
    AxisValue(name = "upward_file", pre = "#pragma STDC FENV_ROUND FE_UPWARD"),
    AxisValue(name = "downward_file", pre = "#pragma STDC FENV_ROUND FE_DOWNWARD"),
    AxisValue(name = "toward_zero_file", pre = "#pragma STDC FENV_ROUND FE_TOWARDZERO"),
    AxisValue(name = "dynamic_file", pre = "#pragma STDC FENV_ROUND FE_DYNAMIC"),
    AxisValue(name = "access_on_file", pre = "#pragma STDC FENV_ACCESS ON"),
    AxisValue(name = "upward_block", text = "#pragma STDC FENV_ROUND FE_UPWARD"),
    AxisValue(name = "upward_after", post = "#pragma STDC FENV_ROUND FE_UPWARD"),
    AxisValue(name = "upward_spliced", pre = "#pragma STDC FENV_\\\nROUND FE_UPWARD")]

let WITNESS = "(int)(1.0 / 3 * 3 != 1)"

//! A value of axis N: how many `__builtin_constant_p` wrap the kernel (`outer`), and whether its edge
//! leaf `L` is `(L + __builtin_constant_p(fold_v))`, a call on a non-constant object inside the
//! operand (`inner`, A3 only: the constant evaluator's float-to-integer conversion past a nested call);
//! `fold_v` is a plain `int`, not the volatile `fold_zero`, which Dumper A takes by another path.
struct Nest {
    name : string
    outer : int
    inner : bool
}

let NESTS <- [Nest(name = "none"), Nest(name = "constant_p", outer = 1), Nest(name = "constant_p_twice", outer = 2),
    Nest(name = "inner", inner = true), Nest(name = "constant_p_inner", outer = 1, inner = true)]

//! One probe: its family, case, type (M), source float type, and the index of its B, C, I, H and N value.
struct Probe {
    family : string
    kcase : Case
    ty : string
    src : string
    site : int
    link : int
    form : int
    mode : int
    nest : int
}

// the index of the value named `name` among `values`
def private value_index(values : array<AxisValue>; name : string) : int {
    for (v, i in values, count()) {
        return i if (v.name == name)
    }
    return -1
}

def private int_type(name : string) : IntType {
    for (t in INT_TYPES) {
        return t if (t.name == name)
    }
    return IntType()
}

//! The probe's id: its axis values joined by `.` (blanks as `_`), stable across slices.
def probe_id(p : Probe) : string {
    let ty = replace(empty(p.kcase.fixed) ? p.ty : p.kcase.fixed, " ", "_")
    let src = p.family == "a3" && !p.kcase.is_float ? ".{replace(p.src, " ", "_")}" : ""
    return "{p.family}.{p.kcase.name}.{ty}{src}.{SITES[p.site].name}.{LINKAGES[p.link].name}.{FORMS[p.form].name}.{MODES[p.mode].name}.{NESTS[p.nest].name}"
}

// `text` with each pair's first text replaced by its second, in one pass
def private fill(text : string; pairs : array<tuple<string; string>>) : string => replace_multiple(text, [for (q in pairs); (text = q._0, replacement = q._1)])

//! `text` with the type's and the source's placeholders filled.
def fill_types(text : string; p : Probe) : string {
    let t = int_type(p.ty)
    let e = t.signed ? t.width - 1 : t.width
    return fill(text, [("$MAX", t.max), ("$MIN", t.min), ("$BITS", "{t.bits}"), ("$T", p.ty), ("$S", p.src), ("$E", "{e}"), ("$F", "{e - 53}")])
}

// whether the kernel's result is a floating value after the nesting
def private float_result(p : Probe) : bool => p.kcase.is_float && NESTS[p.nest].outer == 0

//! Whether every axis value of `p` applies to its kernel: an integer-only site or form takes no floating
//! kernel or leaf, and an inner call (axis N) only an A3 kernel.
def applies(p : Probe) : bool {
    let int_only = (SITES[p.site].int_only && float_result(p)) || (FORMS[p.form].int_only && FLOAT_TYPES |> has_value(fill_types(p.kcase.leaf_ty, p)))
    return !int_only && !(NESTS[p.nest].inner && p.family != "a3")
}

// the significand bits of a source float type (`long double` is a `double` under `LINUX_LONG_DOUBLE`)
def private significand(src : string) : int => src == "float" ? 24 : 53

// whether the blank-separated `words` hold `word`
def private holds(words, word : string) : bool => split(words, " ") |> has_value(word)

//! Whether the kernel's edge is undefined C at the probe's types (`undefined_at`): at every type, at
//! the full-width signed ones (a narrower type promotes into range), and for a conversion at every
//! target but `_Bool` (6.3.1.2 defines it), at the unsigned ones, only from `float`, or at the
//! unsigned ones and the signed ones whose low bound less one is exact in the source; a word no
//! branch names is a panic.
def undefined_edge(p : Probe) : bool {
    let at = p.kcase.undefined_at
    let t = int_type(p.ty)
    if (empty(p.kcase.undefined)) {
        return false
    } elif (at == "every") {
        return true
    } elif (at == "full_signed") {
        return t.signed && t.width == t.bits
    } elif (at == "not_bool") {
        return t.name != "_Bool"
    } elif (at == "unsigned") {
        return !t.signed && t.name != "_Bool"
    } elif (at == "float_source") {
        return p.src == "float" && t.name != "_Bool"
    } elif (at == "unsigned_or_exact") {
        return (!t.signed || t.width <= significand(p.src)) && t.name != "_Bool"
    }
    panic("folds: case {p.kcase.name} names the unknown undefined_at word '{at}'")
}

//! Whether native has no reference for the probe: its edge is undefined (`undefined_edge`) and clang
//! leaves it to run time - the site is no constant context, and no initializer, bound or nest where
//! clang's evaluator folds the kernel (`folds`); an edge holding the witness is reached at run time
//! under no pragma only; the mode is none of the kernel's `defined_modes`. A form holding an undefined
//! operation (`undefined`) has no reference at a site that is no constant context.
[arch(at="../ARCHITECTURE_FOLDS.md#no-reference")]
def no_reference(p : Probe) : bool {
    let evaluation = SITES[p.site].evaluation
    let folded = evaluation == "constant" || (!empty(evaluation) && holds(p.kcase.folds, evaluation)) || (NESTS[p.nest].outer > 0 && holds(p.kcase.folds, "constant_p"))
    let witness_off = find(p.kcase.leaf, "W") >= 0 && MODES[p.mode].name != "none"
    let edge = undefined_edge(p) && !folded && !witness_off && !holds(p.kcase.defined_modes, MODES[p.mode].name)
    return edge || (FORMS[p.form].undefined && evaluation != "constant")
}

//! The ids of `probes` with a native reference: the gate's denominator.
[arch(at="../ARCHITECTURE_FOLDS.md#gate")]
def reference_ids(probes : array<Probe>) : array<string> => [for (p in probes); probe_id(p); where !no_reference(p)]

// the case `c` at each N value with an inner call at every constant context (a `constant` or `bound` site), at type
// int, or at every type of axis M when `every_type`
def private inner_call_points(family : string; c : Case; every_type : bool) : array<Probe> {
    let types <- every_type ? [for (t in INT_TYPES); t.name] : ["int"]
    var points : array<Probe>
    for (site, i in SITES, count()) {
        for (nest, n in NESTS, count()) {
            if (nest.inner && (site.evaluation == "constant" || site.evaluation == "bound")) {
                points |> push_from([for (ty in types); Probe(family = family, kcase = c, ty = ty, src = "double", site = i, nest = n)])
            }
        }
    }
    return <- points
}

// the family's witness case (a1 log_not, a3 neg_half: its condition answers apart folded and run) at
// type int, nothing for another case: each form of `ARM_FORMS` at every condition site under
// upward_file and at every mode at the witness site (a1 `if`, a3 `if_plus_witness`), and the literal at
// every condition site under upward_spliced
def private witness_points(family : string; c : Case) : array<Probe> {
    var points : array<Probe>
    if (c.name != (family == "a1" ? "log_not" : "neg_half")) {
        return <- points
    }
    let witness = family == "a1" ? "if" : "if_plus_witness"
    let up = value_index(MODES, "upward_file")
    points |> reserve(length(ARM_FORMS) * (length(CONDITION_SITES) + length(MODES)) + length(CONDITION_SITES))
    for (f in ARM_FORMS) {
        let form = value_index(FORMS, f)
        for (s in CONDITION_SITES) {
            points |> push(Probe(family = family, kcase = c, ty = "int", src = "double", site = value_index(SITES, s), form = form, mode = up))
        }
        for (m in range(length(MODES))) {
            points |> push(Probe(family = family, kcase = c, ty = "int", src = "double", site = value_index(SITES, witness), form = form, mode = m))
        }
    }
    let spliced = value_index(MODES, "upward_spliced")
    points |> push_from([for (s in CONDITION_SITES); Probe(family = family, kcase = c, ty = "int", src = "double", site = value_index(SITES, s), mode = spliced)])
    return <- points
}

//! The family's slice: each case at the defaults (index 0, type int, source double) with every
//! applicable axis taken through all its values one at a time, plus the pairs B x C and B x H for
//! two undefined cases of the family, the pair N x M at the case label for every case, and each N
//! value with an inner call at every constant context (a `constant` or `bound` site), at type int
//! for every case and at every type for the two cases, and the witness case's forms, sites and modes
//! (`witness_points`).
[arch(at="../ARCHITECTURE_FOLDS.md#slice")]
def slice(family : string) : array<Probe> {
    var probes : array<Probe>
    probes |> reserve(2048)
    var seen : table<string; bool>
    var cases : array<Case>
    if (family == "a1") {
        cases := A1_CASES
    } else {
        cases := A3_CASES
    }
    let pair_cases <- family == "a1" ? ["add_ovf", "neg_min"] : ["nan_div", "neg_one_half"]
    let types <- [for (t in INT_TYPES); t.name]
    let case_label = value_index(SITES, "case_label")
    for (c in cases) {
        let base = Probe(family = family, kcase = c, ty = "int", src = "double")
        var inscope points : array<Probe>
        points |> reserve(256)
        for (ty in types) {
            points |> push(Probe(family = family, kcase = c, ty = ty, src = "double"))
            for (n in range(length(NESTS))) {
                points |> push(Probe(family = family, kcase = c, ty = ty, src = "double", site = case_label, nest = n))
            }
        }
        points |> push_from(inner_call_points(family, c, pair_cases |> has_value(c.name)), witness_points(family, c))
        if (family == "a3") {
            for (s in FLOAT_TYPES) {
                points |> push(Probe(family = family, kcase = c, ty = "int", src = s))
            }
        }
        for (i in range(length(SITES))) {
            var b = base
            b.site = i
            points |> push(b)
            for (j in range(length(LINKAGES))) {
                if (j == 0 || pair_cases |> has_value(c.name)) {
                    b.link = j
                    points |> push(b)
                }
            }
            b.link = 0
            for (j in range(length(MODES))) {
                if (j == 0 || pair_cases |> has_value(c.name)) {
                    b.mode = j
                    points |> push(b)
                }
            }
        }
        for (i in range(length(LINKAGES))) {
            points |> push(Probe(family = family, kcase = c, ty = "int", src = "double", link = i))
        }
        for (i in range(length(FORMS))) {
            points |> push(Probe(family = family, kcase = c, ty = "int", src = "double", form = i))
        }
        for (i in range(length(MODES))) {
            points |> push(Probe(family = family, kcase = c, ty = "int", src = "double", mode = i))
        }
        for (i in range(length(NESTS))) {
            points |> push(Probe(family = family, kcase = c, ty = "int", src = "double", nest = i))
        }
        for (p in points) {
            let id = probe_id(p)
            if (applies(p) && !key_exists(seen, id)) {
                seen[id] = true
                probes |> push(p)
            }
        }
    }
    return <- probes
}

//! The C of one probe: the text before its function, the function, the text after it.
def probe_c(p : Probe) : tuple<pre : string; fn : string; post : string> {
    let id = probe_id(p)
    let fname = "p_" + replace(id, ".", "_")
    let n = replace(id, ".", "_")
    let wit = MODES[p.mode].name == "none" ? "1" : WITNESS
    let leaf = replace(fill_types(p.kcase.leaf, p), "W", wit)
    let lt = fill_types(p.kcase.leaf_ty, p)
    let form = FORMS[p.form]
    let fill_leaf = @(text : string) : string {
        return fill(text, [("@LT", lt), ("@L", leaf), ("@N", n)])
    }
    let nest = NESTS[p.nest]
    let formed = invoke(fill_leaf, form.text)
    let bare = replace(fill_types(p.kcase.expr, p), "@L", nest.inner ? "({formed} + __builtin_constant_p(fold_v))" : formed)
    let kernel = repeat("__builtin_constant_p(", nest.outer) + bare + repeat(")", nest.outer)
    let rt = float_result(p) ? "double" : "long long"
    let site = SITES[p.site]
    let fill_site = @(text : string) : string {
        return fill(text, [("@C", "(({kernel}) > 0)"), ("@K", "({kernel})"), ("@R", rt), ("@N", n), ("W", wit)])
    }
    let link = LINKAGES[p.link]
    let local = form.name == "const_local_runtime" ? invoke(fill_leaf, "const @LT l_@N = (@LT)(@L + fold_zero); ") : ""
    let fmt = float_result(p) ? "%.17g" : "%lld"
    let pre = join([for (t in [replace(link.pre, "@F", fname), invoke(fill_leaf, form.pre), invoke(fill_site, site.pre)]); t; where !empty(t)], "\n")
    let body = "\{\n{MODES[p.mode].text}\n    {rt} r = 0; {local}{invoke(fill_site, site.text)}\n    printf(\"@fold %s {fmt}\\n\", \"{id}\", r); fflush(stdout);\n\}\n"
    let post = join([for (t in [replace(link.post, "@F", fname), invoke(fill_leaf, form.post)]); t; where !empty(t)], "\n")
    return (pre = pre, fn = "{replace(link.text, "@F", fname)} {body}", post = post)
}

//! A C unit of `probes`, all of one mode (axis H): the mode's top, the probes in order, main calling each.
def unit_c(probes : array<Probe>) : string {
    let mode = MODES[probes[0].mode]
    return build_string() $(var w) {
        w |> write("#include <stdio.h>\n{mode.pre}\nvolatile int fold_one = 1;\nvolatile int fold_zero = 0; int fold_v;\n")
        for (p, i in probes, count()) {
            let c = probe_c(p)
            w |> write("/* probe {i} */\n{c.pre}\n{c.fn}{c.post}\n")
        }
        w |> write("{mode.post}\nint main(void) \{\n    setvbuf(stdout, 0, _IONBF, 0);\n")
        for (p in probes) {
            w |> write("    p_{replace(probe_id(p), ".", "_")}();\n")
        }
        w |> write("    return 0;\n\}\n")
    }
}

//! A run of one unit: `failed` with the diagnostic and the unit line it names (0 for none) when the
//! unit built or converted to nothing, else each printed probe's value by id and the run's ending
//! (`exit <rc>`).
struct UnitRun {
    failed : bool
    text : string
    line : int
    values : table<string; string>
    ending : string
}

//! `output`'s first line holding `mark`, from just past it, the unit's path `unit` and its file
//! name as `<unit>` and no `|`; else its first line that is not empty.
def diagnostic(output, mark, unit : string) : string {
    for (ln in split(output, "\n")) {
        let at = find(ln, mark)
        if (at >= 0) {
            let text = slice(ln, at + length(mark))
            return replace(replace(replace(text, unit, "<unit>"), base_name(unit), "<unit>"), "|", "/")
        }
    }
    let lines <- [for (ln in split(output, "\n")); ln; where !empty(ln)]
    return empty(lines) ? "no output" : replace(replace(lines[0], unit, "<unit>"), "|", "/")
}

//! The line number after the first `<unit>:` of `output` (0 when there is none).
def unit_line(output, unit : string) : int {
    for (part, i in split(output, unit + ":"), count()) {
        var line = 0
        for (ch in part) {
            if (!is_number(ch)) {
                break
            }
            line = line * 10 + ch - '0'
        }
        if (i > 0 && line > 0) {
            return line
        }
    }
    return 0
}

//! The index of the probe whose block of the unit text `text` holds line `line`, by the
//! `/* probe <i> */` line before each block; -1 when the line lies before the first.
def probe_at_line(text : string; line : int) : int {
    var at = -1
    for (ln, i in split(text, "\n"), count(1)) {
        if (i > line) {
            break
        } elif (ln |> starts_with("/* probe ")) {
            at++
        }
    }
    return at
}

//! The `@fold <id> <value>` lines of `output` as `values`.
def fold_values(output : string; var values : table<string; string>) {
    for (ln in split(output, "\n")) {
        let at = find(ln, "@fold ")
        if (at >= 0) {
            var inscope parts <- split(slice(ln, at + 6), " ")
            if (length(parts) >= 2) {
                values[parts[0]] = "v {parts[1]}"
            }
        }
    }
}

//! The pinned clang's flags: Dumper A's (`DUMPER_FLAGS`, `LINUX_LONG_DOUBLE`), -O0 and the suites' dialect.
def native_flags() : array<string> {
    var flags := DUMPER_FLAGS
    flags |> push_from([LINUX_LONG_DOUBLE, "-O0", "-std=gnu17"])
    return <- flags
}

//! `c_path` built by the pinned clang and run.
[arch(at="../ARCHITECTURE_FOLDS.md#answers")]
def native_unit(c_path : string) : UnitRun {
    var res : UnitRun
    let run = native_run(default_clang(), native_flags(), c_path, c_path + ".bin", 30.0)
    if (!run.built) {
        res.failed = true
        let link = find(run.output, "undefined reference") >= 0
        res.text = "rejects: " + diagnostic(run.output, link ? "undefined reference" : "error: ", c_path)
        res.line = unit_line(run.output, c_path)
        return <- res
    }
    fold_values(run.output, res.values)
    res.ending = "exit {run.rc}"
    return <- res
}

//! `c_path` converted by the dumper `dumper` (`a` or `c`) of the checkout `tree` and run on the
//! interpreter, by that tree's `converter/main.das` as a child process run in `tree`; the child's
//! whole output is kept beside the unit as `<unit>.<dumper>.log`.
[arch(at="../ARCHITECTURE_FOLDS.md#answers")]
def dumper_unit(tree, dumper, c_path : string) : UnitRun {
    var res : UnitRun
    var dirs <- [path_join(tree, "dasCRuntime"), path_join(tree, "c_runtime")]
    for (f in ["dasFlex", "dasBison"]) {
        let d = path_join(tree, "fetch/{f}")
        if (stat(d).is_dir) {
            dirs |> push(d)
        }
    }
    var cmd <- daslang_cmd(dirs)
    let out_dir = c_path + ".{dumper}"
    cmd |> push_from([path_join(tree, "converter/main.das"), "--", c_path, "--target", "linux", "--dumper", dumper, "--out", out_dir, "--run", "interp"])
    var output : string
    run_and_capture(cmd, tree, ["DAS_LOG_LEVEL=info"], output, 900.0)
    fopen("{out_dir}.log", "wb") $(f) {
        fwrite(f, output)
    }
    let ran = find(output, "c2das: interp exited ")
    if (ran < 0) {
        res.failed = true
        res.text = "refuses: " + diagnostic(output, "c2das: ", c_path)
        res.line = unit_line(output, c_path)
        return <- res
    }
    fold_values(output, res.values)
    res.ending = "exit " + split(slice(output, ran + 21), "\n")[0]
    return <- res
}

// the unit `tag` names beside the unit `unit_path`, a `.c` file too
def private sub_unit(unit_path, tag : string) : string => slice(unit_path, 0, length(unit_path) - 2) + tag + ".c"

//! The answer of every probe of `group` (in its unit order) by `run`: a unit that built to nothing
//! runs the probe its diagnostic's line names alone and the others in a unit of their own; one whose
//! diagnostic names no probe, or that printed nothing, is halved until each probe stands alone; a
//! run that stopped answers for its first silent probe alone, the probes after it run again in a
//! unit of their own.
[arch(at="../ARCHITECTURE_FOLDS.md#answers")]
def answer_group(group : array<Probe>; unit_path : string; run : lambda<(c_path : string) : UnitRun>; var answers : table<string; string>) {
    let text = unit_c(group)
    fopen(unit_path, "wb") $(f) {
        fwrite(f, text)
    }
    var res <- invoke(run, unit_path)
    let n = length(group)
    if (res.failed || (n > 1 && empty(res.values))) {
        if (n == 1) {
            answers[probe_id(group[0])] = res.text
            return
        }
        let at = res.line > 0 ? probe_at_line(text, res.line) : -1
        if (at >= 0) {
            answer_group([group[at]], sub_unit(unit_path, "l"), run, answers)
            answer_group([for (p, i in group, count()); p; where i != at], sub_unit(unit_path, "o"), run, answers)
        } else {
            answer_group([for (p, i in group, count()); p; where i < n / 2], sub_unit(unit_path, "a"), run, answers)
            answer_group([for (p, i in group, count()); p; where i >= n / 2], sub_unit(unit_path, "b"), run, answers)
        }
        return
    }
    var silent : array<Probe>
    for (p in group) {
        let id = probe_id(p)
        if (key_exists(res.values, id)) {
            answers[id] = res.values[id]
        } else {
            silent |> push(p)
        }
    }
    if (empty(silent)) {
        return
    }
    if (n == 1) {
        answers[probe_id(group[0])] = res.ending
        return
    }
    answer_group([silent[0]], sub_unit(unit_path, "s"), run, answers)
    if (length(silent) > 1) {
        answer_group([for (p, i in silent, count()); p; where i > 0], sub_unit(unit_path, "r"), run, answers)
    }
}

//! The units of `probes`: one per mode, at most `size` probes, the probes in `alone` one per unit.
def group_units(probes : array<Probe>; size : int; alone : table<string; bool>) : array<array<Probe>> {
    var units : array<array<Probe>>
    for (m in range(length(MODES))) {
        var inscope cur : array<Probe>
        cur |> reserve(size)
        for (p in probes) {
            if (p.mode != m) {
                continue
            } elif (key_exists(alone, probe_id(p))) {
                units |> emplace([p])
            } else {
                cur |> push(p)
                if (length(cur) >= size) {
                    units |> emplace(cur)
                }
            }
        }
        if (!empty(cur)) {
            units |> emplace(cur)
        }
    }
    return <- units
}

//! One dumper's verdict against the native answer: "" when they agree.
[arch(at="../ARCHITECTURE_FOLDS.md#verdict")]
def side_verdict(native, got, side : string) : string {
    if (native |> starts_with("rejects")) {
        return got |> starts_with("refuses") ? "" : "{side}-ACCEPTS-WHERE-CLANG-REJECTS"
    } elif (got |> starts_with("refuses")) {
        return "{side}-REFUSES"
    } elif (native |> starts_with("v ") && got |> starts_with("exit")) {
        return "{side}-EXITS"
    } elif (native == got || (native |> starts_with("exit") && got |> starts_with("exit"))) {
        return ""
    }
    return "{side}-DIFFERS"
}

//! The gate of a table: "" unless more than half of the probes of `ids` with a native value are
//! refused by both dumpers, else `measured nothing: <n> of <m> probes refused by both dumpers`.
[arch(at="../ARCHITECTURE_FOLDS.md#gate")]
def measured_nothing(ids : array<string>; native, a, c : table<string; string>) : string {
    var refused = 0
    var measured = 0
    for (id in ids) {
        if ((native?[id] ?? "") |> starts_with("v ")) {
            measured++
            if ((a?[id] ?? "") |> starts_with("refuses") && (c?[id] ?? "") |> starts_with("refuses")) {
                refused++
            }
        }
    }
    return 2 * refused > measured ? "measured nothing: {refused} of {measured} probes refused by both dumpers" : ""
}

//! The folder of the units of the table `out`: `compare/work/folds/<its stem>` under the current
//! directory, as an absolute path, so that a child run in another checkout finds the units.
def work_folder(out : string) : string => path_join(getcwd(), "compare/work/folds/{stem(out)}")

//! The verdict of a line: `same`, or each dumper's verdict joined by `+`; for a probe without a
//! native reference (`undefined`) that native does not reject, `NO-REFERENCE-AGREE` when the two
//! dumpers' answers are equal and `NO-REFERENCE-SPLIT` else.
[arch(at="../ARCHITECTURE_FOLDS.md#no-reference")]
def verdict(native, a, c : string; undefined : bool = false) : string {
    if (undefined && !(native |> starts_with("rejects"))) {
        return a == c ? "NO-REFERENCE-AGREE" : "NO-REFERENCE-SPLIT"
    }
    let parts <- [for (v in [side_verdict(native, a, "A"), side_verdict(native, c, "C")]); v; where !empty(v)]
    return empty(parts) ? "same" : join(parts, "+")
}

//! A table line: `id | axis values | native | A | C | verdict`.
def table_line(p : Probe; native, a, c : string) : string {
    let src = p.family == "a3" ? " s={p.src}" : ""
    let axes = "k={p.kcase.name} m={empty(p.kcase.fixed) ? p.ty : p.kcase.fixed}{src} b={SITES[p.site].name} c={LINKAGES[p.link].name} i={FORMS[p.form].name} h={MODES[p.mode].name} n={NESTS[p.nest].name}"
    return "{probe_id(p)} | {axes} | {native} | {a} | {c} | {verdict(native, a, c, no_reference(p))}"
}

// `x` with one decimal
def private tenths(x : float) : string => fmt(":.1f", double(x))

//! The header of a table over `families`: the slice, each axis's values, the probe count, the count
//! of lines without a native reference and each dumper's refusals among them, the dumpers' commit,
//! the clang version and the machine minutes.
def table_header(families : array<string>; count, undefined, refused_a, refused_c : int; commit, clang : string; minutes : float) : string {
    let cases = join([for (c in A1_CASES); "a1.{c.name}"], " ") + " " + join([for (c in A3_CASES); "a3.{c.name}"], " ")
    let axes <- [("A", cases), ("M", join([for (t in INT_TYPES); t.name], ", ")), ("S", join(FLOAT_TYPES, ", ")),
        ("B", join([for (v in SITES); v.name], " ")), ("C", join([for (v in LINKAGES); v.name], " ")), ("I", join([for (v in FORMS); v.name], " ")),
        ("H", join([for (v in MODES); v.name], " ")), ("N", join([for (v in NESTS); v.name], " "))]
    let slice_line = "# slice: families {join(families, " ")}; each case at the defaults (the first value of each axis, M int, S double) with each axis through all its values; pairs B x C and B x H for a1.add_ovf a1.neg_min a3.nan_div a3.neg_one_half; pair N x M at b=case_label (n=none included); N inner and constant_p_inner (a3 only) at every constant context (b=case_label enumerator array_bound static_block static_file static_assert) at M int, and at every M for a3.nan_div a3.neg_one_half; witness cases a1.log_not (b=if) a3.neg_half (b=if_plus_witness): I literal const_after dead_* sizeof_later short_circuit live_* x every condition site (b=if if_plus_witness while do for ternary and_left or_left) at h=upward_file and x every H at the witness site, and the condition sites at h=upward_spliced\n"
    let axis_lines = join([for (a in axes); "# axis {a._0}: {a._1}\n"], "")
    return slice_line + axis_lines + "# probes: {count}; no native reference: {undefined} (refused A: {refused_a}, C: {refused_c}); dumpers' commit: {commit}; clang: {clang}; minutes: {tenths(minutes)}\n# id | axis values | native | A | C | verdict\n"
}

//! The ids of the lines of `probes` without a native reference: no native reference (`no_reference`)
//! and a native answer that is no rejection.
[arch(at="../ARCHITECTURE_FOLDS.md#no-reference")]
def no_reference_lines(probes : array<Probe>; native : table<string; string>) : array<string> => <- [for (p in probes); probe_id(p); where no_reference(p) && !((native?[probe_id(p)] ?? "") |> starts_with("rejects"))]

//! How many of `ids` a dumper's `answers` refuse.
def refusals(ids : array<string>; answers : table<string; string>) : int => length([for (id in ids); id; where(answers?[id] ?? "") |> starts_with("refuses")])

//! The lines of a table file by id; the header lines (`#`) are skipped.
def table_lines(text : string) : table<string; string> {
    return <- {for (ln in split(text, "\n")); split(ln, " | ")[0] => ln; where !empty(ln) && !(ln |> starts_with("#"))}
}

def private line_verdict(ln : string) : string {
    let cells <- split(ln, " | ")
    return cells[length(cells) - 1]
}

// a table line past its native cell: the dumpers' cells and the verdict
def private dumper_part(ln : string) : string {
    let cells <- split(ln, " | ")
    return length(cells) < 6 ? ln : join([cells[3], cells[4], cells[5]], " | ")
}

//! The lines that moved between the tables `head` and `main`, sorted by id, each marked
//! `REGRESSION` when it differs from native on head and not on main, `UB-MOVED` when it has no
//! native reference on both, where a line moving only in its native cell is not one that moved;
//! `regressions` counts the REGRESSION lines.
[arch(at="../ARCHITECTURE_FOLDS.md#compare-mode")]
def moved_lines(head, main : string; var regressions : int&) : array<string> {
    var out : array<string>
    var hl <- table_lines(head)
    var ml <- table_lines(main)
    var ids <- [for (id in keys(hl)); id]
    ids |> push_from([for (id in keys(ml)); id; where !key_exists(hl, id)])
    sort(ids)
    regressions = 0
    for (id in ids) {
        if (!key_exists(ml, id)) {
            out |> push("only on head: {hl[id]}")
        } elif (!key_exists(hl, id)) {
            out |> push("only on main: {ml[id]}")
        } elif (hl[id] != ml[id]) {
            let hv = line_verdict(hl[id])
            let mv = line_verdict(ml[id])
            let undefined = hv |> starts_with("NO-REFERENCE")
            let both_undefined = undefined && mv |> starts_with("NO-REFERENCE")
            if (both_undefined && dumper_part(hl[id]) == dumper_part(ml[id])) {
                continue
            }
            let regression = hv != "same" && !undefined && mv == "same"
            if (regression) {
                regressions++
            }
            let marker = regression ? "REGRESSION " : both_undefined ? "UB-MOVED " : ""
            out |> push("{marker}head: {hl[id]}")
            out |> push("{repeat(" ", length(marker))}main: {ml[id]}")
        }
    }
    return <- out
}

//! The command line of `run.das`.
[CommandLineArgs]
struct FoldArgs {
    @clarg_doc = "a kernel family to probe: a1 (integer arithmetic and its undefined set) or a3 (conversions); repeatable, both when none is named"
    family : array<string>
    @clarg_doc = "only the probes whose id holds this text"
    filter : string
    @clarg_doc = "the most probes in one unit"
    group : int = 100
    @clarg_doc = "the checkout whose dumpers convert (the repository root when none is named)"
    tree : string
    @clarg_doc = "the table file to write (compare/work/folds/table.txt when none is named)"
    out : string
    @clarg_doc = "compare two table files, head then main: print the lines that moved; exit 1 when one is a REGRESSION"
    compare : bool
    @clarg_positional
    tables : array<string>
}

def private first_line(args : array<string>; cwd : string) : string {
    var out : string
    let noenv : array<string>
    run_and_capture(args, cwd, noenv, out, 60.0)
    return split(out, "\n")[0]
}

//! The probes of the slices of `families` whose id holds `filter` (all of them when it is empty).
def select_probes(families : array<string>; filter : string) : array<Probe> {
    var probes : array<Probe>
    for (f in families) {
        probes |> push_from([for (p in slice(f)); p; where empty(filter) || find(probe_id(p), filter) >= 0])
    }
    return <- probes
}

//! The command line's run: a table, or with `--compare` the moved lines of two tables.
def run_folds(args : FoldArgs) : int {
    if (args.compare) {
        if (length(args.tables) != 2) {
            to_log(LOG_ERROR, "folds: --compare takes two table files, head then main\n")
            return 1
        }
        var regressions = 0
        for (ln in moved_lines(fread(args.tables[0]), fread(args.tables[1]), regressions)) {
            print("{ln}\n")
        }
        print("regressions: {regressions}\n")
        return regressions > 0 ? 1 : 0
    }
    let t0 = ref_time_ticks()
    let tree = get_full_file_name(empty(args.tree) ? "." : args.tree)
    var families := args.family
    if (empty(families)) {
        families |> push_from(["a1", "a3"])
    }
    let probes <- select_probes(families, args.filter)
    let out = empty(args.out) ? "compare/work/folds/table.txt" : args.out
    let work = work_folder(out)
    for (side in ["native", "a", "c"]) {
        mkdir_rec(path_join(work, side))
    }
    var native, a, c : table<string; string>
    var alone : table<string; bool>
    let first <- group_units(probes, args.group, alone)
    let native_run = @(path : string) : UnitRun {
        return <- native_unit(path)
    }
    for (u, i in first, count()) {
        answer_group(u, path_join(work, "native/u{i}.c"), native_run, native)
    }
    for (p in probes) {
        let ans = native[probe_id(p)]
        if (!(ans |> starts_with("v "))) {
            alone[probe_id(p)] = true
        }
    }
    let units <- group_units(probes, args.group, alone)
    for (u, i in units, count()) {
        let run_a = @(path : string) : UnitRun {
            return <- dumper_unit(tree, "a", path)
        }
        let run_c = @(path : string) : UnitRun {
            return <- dumper_unit(tree, "c", path)
        }
        answer_group(u, path_join(work, "a/u{i}.c"), run_a, a)
        answer_group(u, path_join(work, "c/u{i}.c"), run_c, c)
    }
    let commit = first_line(["git", "rev-parse", "--short", "HEAD"], tree)
    let dirty = first_line(["git", "status", "--porcelain", "--untracked-files=no"], tree)
    let minutes = float(double(get_time_nsec(t0)) / 60000000000.0lf)
    let text = build_string() $(var w) {
        let undefined <- no_reference_lines(probes, native)
        w |> write(table_header(families, length(probes), length(undefined), refusals(undefined, a), refusals(undefined, c), empty(dirty) ? commit : "{commit}+dirty", first_line([default_clang(), "--version"], ""), minutes))
        for (p in probes) {
            let id = probe_id(p)
            w |> write(table_line(p, native[id], a[id], c[id]) + "\n")
        }
    }
    fopen(out, "wb") $(f) {
        fwrite(f, text)
    }
    print("{out}: {length(probes)} probes, {tenths(minutes)} minutes\n")
    let gate = measured_nothing(reference_ids(probes), native, a, c)
    if (!empty(gate)) {
        print("{gate}\n")
        return 1
    }
    return 0
}
