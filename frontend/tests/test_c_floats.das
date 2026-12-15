options gen2
require dastest/testing_boost public
require strings
require ../c_floats.das

//! `frontend/c_floats.das`: floating constants rounded to their type and printed as Dumper A
//! writes them, each expectation clang's value text read back by the C library's `strtod` and
//! printed by `%a`, as Dumper A does: halfway cases both ways, subnormals, the largest finite,
//! overflow to infinity, underflow to zero, hex floats with many digits, and `float` constants
//! through clang's nine-digit decimal text.

// literal `spelled` with its suffix as Dumper A writes its value
def private written(spelled : string) : string {
    let last = to_lower(slice(spelled, length(spelled) - 1))
    let kind = last == "f" ? "float" : last == "l" ? "long double" : "double"
    return c_float_literal(kind == "double" ? spelled : slice(spelled, 0, length(spelled) - 1), kind)
}

[test(description = "double and long double constants: halfway cases to even, subnormals and their halfway cases, the largest finite, overflow and underflow, hex floats with many digits")]
def test_doubles(t : T?) {
    t |> equal(written("0.1"), "0x1.999999999999ap-4")
    t |> equal(written("1.5"), "0x1.8p+0")
    t |> equal(written("4.9e-324"), "0x0.0000000000001p-1022")
    t |> equal(written("2.4703282292062327e-324"), "0x0p+0")
    t |> equal(written("2.4703282292062328e-324"), "0x0.0000000000001p-1022")
    t |> equal(written("1.7976931348623157e308"), "0x1.fffffffffffffp+1023")
    t |> equal(written("1.7976931348623158e308"), "0x1.fffffffffffffp+1023")
    t |> equal(written("1e-400"), "0x0p+0")
    t |> equal(written("1e400"), "inf")
    t |> equal(written("9007199254740993.0"), "0x1p+53")
    t |> equal(written("9007199254740995.0"), "0x1.0000000000002p+53")
    t |> equal(written("0x1.fffffffffffff8p0"), "0x1p+1")
    t |> equal(written("0x1.000000000000000000001p0"), "0x1p+0")
    t |> equal(written("0x.8p1"), "0x1p+0")
    t |> equal(written("0x1p-1074"), "0x0.0000000000001p-1022")
    t |> equal(written("0x1p-1075"), "0x0p+0")
    t |> equal(written("0x1.8p-1075"), "0x0.0000000000001p-1022")
    t |> equal(written("2.2250738585072011e-308"), "0x0.fffffffffffffp-1022")
    t |> equal(written("123456789012345678901234567890e-30"), "0x1.f9add3746f65fp-4")
    t |> equal(written("0.0"), "0x0p+0")
    t |> equal(written("1e23"), "0x1.52d02c7e14af6p+76")
    t |> equal(written("5e-324"), "0x0.0000000000001p-1022")
    t |> equal(written("1.5L"), "0x1.8p+0")
    t |> equal(written("0.1L"), "0x1.999999999999ap-4")
    t |> equal(written("9007199254740993.0000000001"), "0x1.0000000000001p+53")
    t |> equal(written("123456789012345678901.5"), "0x1.ac53a7e04bcdap+66")
    t |> equal(written("0x1p4"), "0x1p+4")
}

[test(description = "float constants: rounded to float, then through clang's nine-digit decimal text to a double; the largest, the smallest subnormal, a halfway case, overflow and underflow")]
def test_floats(t : T?) {
    t |> equal(written("0.1f"), "0x1.999999de51c94p-4")
    t |> equal(written("3.4028235e38f"), "0x1.fffffe091ff3dp+127")
    t |> equal(written("1e-45f"), "0x1.ffffffe57d2bcp-150")
    t |> equal(written("1.17549435e-38f"), "0x1.fffffff9fdba8p-127")
    t |> equal(written("16777217.0f"), "0x1p+24")
    t |> equal(written("0.3f"), "0x1.333334015bc21p-2")
    t |> equal(written("1e40f"), "inf")
    t |> equal(written("7e-46f"), "0x0p+0")
}

[test(description = "a linux long double: rounded to x87's 64-bit significand, then through clang's 21-digit text to a double, which can round otherwise than the source straight to a double")]
def test_extended(t : T?) {
    t |> equal(c_float_literal("0x1.00000000000008001p0", "extended"), "0x1p+0")
    t |> equal(c_float_literal("0x1.00000000000008001p0", "long double"), "0x1.0000000000001p+0")
    t |> equal(c_float_literal("2.5", "extended"), "0x1.4p+1")
    t |> equal(c_float_literal("1e5000", "extended"), "inf")
}

[test(description = "a hex-float's integer value truncated toward zero, a negative one's after its `-`; inf, a NaN and a value past 63 bits have none")]
def test_float_integer(t : T?) {
    var v = 0l
    t |> success(c_float_integer("0x1.8p+1", v) && v == 3l)
    t |> success(c_float_integer("0x1p-1", v) && v == 0l)
    t |> success(c_float_integer("0x0p+0", v) && v == 0l)
    t |> success(c_float_integer("0x1p+62", v) && v == 4611686018427387904l)
    t |> success(!c_float_integer("0x1p+63", v))
    t |> success(!c_float_integer("inf", v))
    t |> success(c_float_integer("0x1.fffffffffffffp-12", v) && v == 0l)
    t |> success(!c_float_integer("0x1.8p+63", v))
    t |> success(c_float_integer("-0x1.8p+1", v) && v == -3l)
    t |> success(!c_float_integer("-inf", v))
    t |> success(!c_float_integer("nan(0x0)", v))
}

[test(description = "a C-IR floating literal's value: a hex-float, `inf` and `nan(0x0)`, each after a `-` for a negative one")]
def test_float_of_hex(t : T?) {
    let half = c_float_of_hex("-0x1.8p+0")
    t |> success(half.neg && !half.nan && c_float_compared(half, c_float_negated(c_float_of_hex("0x1.8p+0"))) == 0)
    let inf = c_float_of_hex("-inf")
    t |> success(inf.inf && inf.neg)
    let nan = c_float_of_hex("nan(0x0)")
    t |> success(nan.nan && !nan.neg)
    let neg_nan = c_float_of_hex("-nan(0x0)")
    t |> success(neg_nan.nan && neg_nan.neg)
}

[test(description = "a decimal constant whose exponent is far past any type's range saturates to inf or underflows to 0 at once, as clang gives it", timeout = 30)]
def test_huge_exponents(t : T?) {
    t |> equal(written("1e9999999999"), "inf")
    t |> equal(written("1e-9999999999"), "0x0p+0")
    t |> equal(written("1e9999999999L"), "inf")
}

[test(description = "a linux long double whose rounding to 64 bits carries out of the significand is the next power of two, never 0")]
def test_extended_carry(t : T?) {
    t |> equal(c_float_literal("0x1.ffffffffffffffffp0", "extended"), "0x1p+1")
    t |> equal(c_float_literal("1.99999999999999999999", "extended"), "0x1p+1")
}

// literal `spelled` (a leading `-` negates it) of kind `kind` read in direction `mode`, exact
def private operand(spelled : string; kind : string; mode : int) : CFloatValue {
    let negative = starts_with(spelled, "-")
    var v <- c_float_exact(negative ? slice(spelled, 1) : spelled, kind, mode)
    return <- negative ? c_float_negated(v) : v
}

// operation `op` folded in direction `mode` and printed as `%a` prints its value read as a double:
// `/ * + -` over literals `a` and `b` of kind `kind`, `i` integer `a` converted to `kind`, `c` double
// `a / b` converted to `kind`, `l` literal `a` of kind `kind`
def private folded(mode : int; kind, op, a, b : string) : string {
    let v <- computed(mode, kind, op, a, b)
    // a `float` value is a double's exactly, which `%a` prints
    let text = c_float_text(v, kind == "float" ? "double" : kind)
    return text.neg ? "-{text.text}" : text.text
}

// the value `folded` prints
def private computed(mode : int; kind, op, a, b : string) : CFloatValue {
    if (op == "l") {
        return <- operand(a, kind, mode)
    } elif (op == "i") {
        return <- c_float_rounded(c_float_of_int(to_int64(a), false), kind, mode)
    } elif (op == "c") {
        return <- c_float_rounded(c_float_quotient(operand(a, "double", mode), operand(b, "double", mode), "double", mode), kind, mode)
    } elif (op == "/") {
        return <- c_float_quotient(operand(a, kind, mode), operand(b, kind, mode), kind, mode)
    } elif (op == "*") {
        return <- c_float_rounded(c_float_product(operand(a, kind, mode), operand(b, kind, mode)), kind, mode)
    }
    return <- c_float_rounded(c_float_sum(operand(a, kind, mode), operand(b, kind, mode), op == "-", mode), kind, mode)
}

// per rounding direction: kind, operation, operands, and what the native -O0 build of the g1b probe
// row named after it prints for the folded static (clang 22.1.8, x86_64 linux); the sticky rows'
// quotient has three zero bits past the precision and a nonzero remainder
let private FOLDS = [
    (C_ROUND_UP, "double", "/", "1.0", "0x1.fffffff8p-1", "0x1.0000000400001p+0"), // sticky: up
    (C_ROUND_DOWN, "double", "/", "1.0", "0x1.fffffff8p-1", "0x1.00000004p+0"), // sticky: dn
    (C_ROUND_DOWN, "double", "/", "-1.0", "0x1.fffffff8p-1", "-0x1.0000000400001p+0"), // sticky: dnn
    (C_ROUND_NEAREST, "double", "/", "1.0", "0x1.fffffff8p-1", "0x1.00000004p+0"), // sticky: nr
    (C_ROUND_NEAREST, "float", "/", "1.0", "3.0", "0x1.555556p-2"), // ops_near: f_div
    (C_ROUND_NEAREST, "float", "*", "0x1.000002p0", "0x1.000002p0", "0x1.000004p+0"), // ops_near: f_mul
    (C_ROUND_NEAREST, "float", "i", "16777217", "", "0x1p+24"), // ops_near: f_i
    (C_ROUND_NEAREST, "float", "c", "1.0", "3.0", "0x1.555556p-2"), // ops_near: f_dc
    (C_ROUND_NEAREST, "float", "/", "-1.0", "3.0", "-0x1.555556p-2"), // ops_near: f_neg
    (C_ROUND_NEAREST, "double", "/", "1.0", "3.0", "0x1.5555555555555p-2"), // ops_near: d_div
    (C_ROUND_NEAREST, "double", "*", "0x1.0000000000001p0", "0x1.0000000000001p0", "0x1.0000000000002p+0"), // ops_near: d_mul
    (C_ROUND_NEAREST, "double", "i", "9007199254740993", "", "0x1p+53"), // ops_near: d_i
    (C_ROUND_NEAREST, "double", "+", "1.0", "0x1p-60", "0x1p+0"), // ops_near: d_add
    (C_ROUND_NEAREST, "double", "-", "1.0", "0x1p-60", "0x1p+0"), // ops_near: d_sub
    (C_ROUND_NEAREST, "double", "/", "-1.0", "3.0", "-0x1.5555555555555p-2"), // ops_near: d_neg
    (C_ROUND_NEAREST, "double", "*", "0x1p-1074", "0.5", "0x0p+0"), // ops_near: d_sub0
    (C_ROUND_NEAREST, "double", "*", "-0x1p-1074", "0.5", "-0x0p+0"), // ops_near: d_subn
    (C_ROUND_NEAREST, "double", "*", "0x1.fffffffffffffp1023", "2.0", "inf"), // ops_near: d_ovf
    (C_ROUND_NEAREST, "double", "*", "-0x1.fffffffffffffp1023", "2.0", "-inf"), // ops_near: d_ovfn
    (C_ROUND_NEAREST, "float", "*", "0x1p-149", "0.5", "0x0p+0"), // ops_near: f_sub0
    (C_ROUND_NEAREST, "float", "*", "0x1.fffffep127", "2.0", "inf"), // ops_near: f_ovf
    (C_ROUND_NEAREST, "extended", "/", "1.0", "3.0", "0x1.5555555555555p-2"), // ops_near: l_div
    (C_ROUND_NEAREST, "float", "l", "0.1", "", "0x1.99999ap-4"), // lit_near: sf
    (C_ROUND_NEAREST, "float", "l", "0x1.0000011p0", "", "0x1.000002p+0"), // lit_near: sfh
    (C_ROUND_NEAREST, "double", "l", "0.1", "", "0x1.999999999999ap-4"), // lit_near: sd
    (C_ROUND_NEAREST, "double", "l", "0x1.00000000000008p0", "", "0x1p+0"), // lit_near: sdh
    (C_ROUND_NEAREST, "extended", "l", "0.1", "", "0x1.999999999999ap-4"), // lit_near: sl
    (C_ROUND_UP, "float", "/", "1.0", "3.0", "0x1.555556p-2"), // ops_up: f_div
    (C_ROUND_UP, "float", "*", "0x1.000002p0", "0x1.000002p0", "0x1.000006p+0"), // ops_up: f_mul
    (C_ROUND_UP, "float", "i", "16777217", "", "0x1.000002p+24"), // ops_up: f_i
    (C_ROUND_UP, "float", "c", "1.0", "3.0", "0x1.555556p-2"), // ops_up: f_dc
    (C_ROUND_UP, "float", "/", "-1.0", "3.0", "-0x1.555554p-2"), // ops_up: f_neg
    (C_ROUND_UP, "double", "/", "1.0", "3.0", "0x1.5555555555556p-2"), // ops_up: d_div
    (C_ROUND_UP, "double", "*", "0x1.0000000000001p0", "0x1.0000000000001p0", "0x1.0000000000003p+0"), // ops_up: d_mul
    (C_ROUND_UP, "double", "i", "9007199254740993", "", "0x1.0000000000001p+53"), // ops_up: d_i
    (C_ROUND_UP, "double", "+", "1.0", "0x1p-60", "0x1.0000000000001p+0"), // ops_up: d_add
    (C_ROUND_UP, "double", "-", "1.0", "0x1p-60", "0x1p+0"), // ops_up: d_sub
    (C_ROUND_UP, "double", "/", "-1.0", "3.0", "-0x1.5555555555555p-2"), // ops_up: d_neg
    (C_ROUND_UP, "double", "*", "0x1p-1074", "0.5", "0x0.0000000000001p-1022"), // ops_up: d_sub0
    (C_ROUND_UP, "double", "*", "-0x1p-1074", "0.5", "-0x0p+0"), // ops_up: d_subn
    (C_ROUND_UP, "double", "*", "0x1.fffffffffffffp1023", "2.0", "inf"), // ops_up: d_ovf
    (C_ROUND_UP, "double", "*", "-0x1.fffffffffffffp1023", "2.0", "-0x1.fffffffffffffp+1023"), // ops_up: d_ovfn
    (C_ROUND_UP, "float", "*", "0x1p-149", "0.5", "0x1p-149"), // ops_up: f_sub0
    (C_ROUND_UP, "float", "*", "0x1.fffffep127", "2.0", "inf"), // ops_up: f_ovf
    (C_ROUND_UP, "extended", "/", "1.0", "3.0", "0x1.5555555555555p-2"), // ops_up: l_div
    (C_ROUND_UP, "float", "l", "0.1", "", "0x1.99999ap-4"), // lit_up: sf
    (C_ROUND_UP, "float", "l", "0x1.0000011p0", "", "0x1.000002p+0"), // lit_up: sfh
    (C_ROUND_UP, "double", "l", "0.1", "", "0x1.999999999999ap-4"), // lit_up: sd
    (C_ROUND_UP, "double", "l", "0x1.00000000000008p0", "", "0x1.0000000000001p+0"), // lit_up: sdh
    (C_ROUND_UP, "extended", "l", "0.1", "", "0x1.999999999999ap-4"), // lit_up: sl
    (C_ROUND_DOWN, "float", "/", "1.0", "3.0", "0x1.555554p-2"), // ops_down: f_div
    (C_ROUND_DOWN, "float", "*", "0x1.000002p0", "0x1.000002p0", "0x1.000004p+0"), // ops_down: f_mul
    (C_ROUND_DOWN, "float", "i", "16777217", "", "0x1p+24"), // ops_down: f_i
    (C_ROUND_DOWN, "float", "c", "1.0", "3.0", "0x1.555554p-2"), // ops_down: f_dc
    (C_ROUND_DOWN, "float", "/", "-1.0", "3.0", "-0x1.555556p-2"), // ops_down: f_neg
    (C_ROUND_DOWN, "double", "/", "1.0", "3.0", "0x1.5555555555555p-2"), // ops_down: d_div
    (C_ROUND_DOWN, "double", "*", "0x1.0000000000001p0", "0x1.0000000000001p0", "0x1.0000000000002p+0"), // ops_down: d_mul
    (C_ROUND_DOWN, "double", "i", "9007199254740993", "", "0x1p+53"), // ops_down: d_i
    (C_ROUND_DOWN, "double", "+", "1.0", "0x1p-60", "0x1p+0"), // ops_down: d_add
    (C_ROUND_DOWN, "double", "-", "1.0", "0x1p-60", "0x1.fffffffffffffp-1"), // ops_down: d_sub
    (C_ROUND_DOWN, "double", "/", "-1.0", "3.0", "-0x1.5555555555556p-2"), // ops_down: d_neg
    (C_ROUND_DOWN, "double", "*", "0x1p-1074", "0.5", "0x0p+0"), // ops_down: d_sub0
    (C_ROUND_DOWN, "double", "*", "-0x1p-1074", "0.5", "-0x0.0000000000001p-1022"), // ops_down: d_subn
    (C_ROUND_DOWN, "double", "*", "0x1.fffffffffffffp1023", "2.0", "0x1.fffffffffffffp+1023"), // ops_down: d_ovf
    (C_ROUND_DOWN, "double", "*", "-0x1.fffffffffffffp1023", "2.0", "-inf"), // ops_down: d_ovfn
    (C_ROUND_DOWN, "float", "*", "0x1p-149", "0.5", "0x0p+0"), // ops_down: f_sub0
    (C_ROUND_DOWN, "float", "*", "0x1.fffffep127", "2.0", "0x1.fffffep+127"), // ops_down: f_ovf
    (C_ROUND_DOWN, "extended", "/", "1.0", "3.0", "0x1.5555555555555p-2"), // ops_down: l_div
    (C_ROUND_DOWN, "float", "l", "0.1", "", "0x1.999998p-4"), // lit_down: sf
    (C_ROUND_DOWN, "float", "l", "0x1.0000011p0", "", "0x1p+0"), // lit_down: sfh
    (C_ROUND_DOWN, "double", "l", "0.1", "", "0x1.9999999999999p-4"), // lit_down: sd
    (C_ROUND_DOWN, "double", "l", "0x1.00000000000008p0", "", "0x1p+0"), // lit_down: sdh
    (C_ROUND_DOWN, "extended", "l", "0.1", "", "0x1.999999999999ap-4"), // lit_down: sl
    (C_ROUND_ZERO, "float", "/", "1.0", "3.0", "0x1.555554p-2"), // ops_zero: f_div
    (C_ROUND_ZERO, "float", "*", "0x1.000002p0", "0x1.000002p0", "0x1.000004p+0"), // ops_zero: f_mul
    (C_ROUND_ZERO, "float", "i", "16777217", "", "0x1p+24"), // ops_zero: f_i
    (C_ROUND_ZERO, "float", "c", "1.0", "3.0", "0x1.555554p-2"), // ops_zero: f_dc
    (C_ROUND_ZERO, "float", "/", "-1.0", "3.0", "-0x1.555554p-2"), // ops_zero: f_neg
    (C_ROUND_ZERO, "double", "/", "1.0", "3.0", "0x1.5555555555555p-2"), // ops_zero: d_div
    (C_ROUND_ZERO, "double", "*", "0x1.0000000000001p0", "0x1.0000000000001p0", "0x1.0000000000002p+0"), // ops_zero: d_mul
    (C_ROUND_ZERO, "double", "i", "9007199254740993", "", "0x1p+53"), // ops_zero: d_i
    (C_ROUND_ZERO, "double", "+", "1.0", "0x1p-60", "0x1p+0"), // ops_zero: d_add
    (C_ROUND_ZERO, "double", "-", "1.0", "0x1p-60", "0x1.fffffffffffffp-1"), // ops_zero: d_sub
    (C_ROUND_ZERO, "double", "/", "-1.0", "3.0", "-0x1.5555555555555p-2"), // ops_zero: d_neg
    (C_ROUND_ZERO, "double", "*", "0x1p-1074", "0.5", "0x0p+0"), // ops_zero: d_sub0
    (C_ROUND_ZERO, "double", "*", "-0x1p-1074", "0.5", "-0x0p+0"), // ops_zero: d_subn
    (C_ROUND_ZERO, "double", "*", "0x1.fffffffffffffp1023", "2.0", "0x1.fffffffffffffp+1023"), // ops_zero: d_ovf
    (C_ROUND_ZERO, "double", "*", "-0x1.fffffffffffffp1023", "2.0", "-0x1.fffffffffffffp+1023"), // ops_zero: d_ovfn
    (C_ROUND_ZERO, "float", "*", "0x1p-149", "0.5", "0x0p+0"), // ops_zero: f_sub0
    (C_ROUND_ZERO, "float", "*", "0x1.fffffep127", "2.0", "0x1.fffffep+127"), // ops_zero: f_ovf
    (C_ROUND_ZERO, "extended", "/", "1.0", "3.0", "0x1.5555555555555p-2"), // ops_zero: l_div
    (C_ROUND_ZERO, "float", "l", "0.1", "", "0x1.999998p-4"), // lit_zero: sf
    (C_ROUND_ZERO, "float", "l", "0x1.0000011p0", "", "0x1p+0"), // lit_zero: sfh
    (C_ROUND_ZERO, "double", "l", "0.1", "", "0x1.9999999999999p-4"), // lit_zero: sd
    (C_ROUND_ZERO, "double", "l", "0x1.00000000000008p0", "", "0x1p+0"), // lit_zero: sdh
    (C_ROUND_ZERO, "extended", "l", "0.1", "", "0x1.999999999999ap-4"), // lit_zero: sl
    (C_ROUND_AWAY, "float", "/", "1.0", "3.0", "0x1.555556p-2"), // ops_away: f_div
    (C_ROUND_AWAY, "float", "*", "0x1.000002p0", "0x1.000002p0", "0x1.000004p+0"), // ops_away: f_mul
    (C_ROUND_AWAY, "float", "i", "16777217", "", "0x1.000002p+24"), // ops_away: f_i
    (C_ROUND_AWAY, "float", "c", "1.0", "3.0", "0x1.555556p-2"), // ops_away: f_dc
    (C_ROUND_AWAY, "float", "/", "-1.0", "3.0", "-0x1.555556p-2"), // ops_away: f_neg
    (C_ROUND_AWAY, "double", "/", "1.0", "3.0", "0x1.5555555555555p-2"), // ops_away: d_div
    (C_ROUND_AWAY, "double", "*", "0x1.0000000000001p0", "0x1.0000000000001p0", "0x1.0000000000002p+0"), // ops_away: d_mul
    (C_ROUND_AWAY, "double", "i", "9007199254740993", "", "0x1.0000000000001p+53"), // ops_away: d_i
    (C_ROUND_AWAY, "double", "+", "1.0", "0x1p-60", "0x1p+0"), // ops_away: d_add
    (C_ROUND_AWAY, "double", "-", "1.0", "0x1p-60", "0x1p+0"), // ops_away: d_sub
    (C_ROUND_AWAY, "double", "/", "-1.0", "3.0", "-0x1.5555555555555p-2"), // ops_away: d_neg
    (C_ROUND_AWAY, "double", "*", "0x1p-1074", "0.5", "0x0.0000000000001p-1022"), // ops_away: d_sub0
    (C_ROUND_AWAY, "double", "*", "-0x1p-1074", "0.5", "-0x0.0000000000001p-1022"), // ops_away: d_subn
    (C_ROUND_AWAY, "double", "*", "0x1.fffffffffffffp1023", "2.0", "inf"), // ops_away: d_ovf
    (C_ROUND_AWAY, "double", "*", "-0x1.fffffffffffffp1023", "2.0", "-inf"), // ops_away: d_ovfn
    (C_ROUND_AWAY, "float", "*", "0x1p-149", "0.5", "0x1p-149"), // ops_away: f_sub0
    (C_ROUND_AWAY, "float", "*", "0x1.fffffep127", "2.0", "inf"), // ops_away: f_ovf
    (C_ROUND_AWAY, "extended", "/", "1.0", "3.0", "0x1.5555555555555p-2"), // ops_away: l_div
    (C_ROUND_AWAY, "float", "l", "0.1", "", "0x1.99999ap-4"), // lit_away: sf
    (C_ROUND_AWAY, "float", "l", "0x1.0000011p0", "", "0x1.000002p+0"), // lit_away: sfh
    (C_ROUND_AWAY, "double", "l", "0.1", "", "0x1.999999999999ap-4"), // lit_away: sd
    (C_ROUND_AWAY, "double", "l", "0x1.00000000000008p0", "", "0x1.0000000000001p+0"), // lit_away: sdh
    (C_ROUND_AWAY, "extended", "l", "0.1", "", "0x1.999999999999ap-4"), // lit_away: sl
]

[test(description = "constants folded in each rounding direction #pragma STDC FENV_ROUND sets - to nearest, upward, downward, toward zero, to nearest from zero: float, double and x87 literals that are not exact, divisions, products, sums, int to float and double to float conversions that round, negative quotients, a subnormal half and an overflow past the largest finite, each the value the native build prints (clang 22.1.8: probes g1b/ops_*.c, lit_*.c, sticky.c)")]
def test_rounding_directions(t : T?) {
    for (row in FOLDS) {
        t |> equal(folded(row._0, row._1, row._2, row._3, row._4), row._5, "{row._0} {row._1} {row._3} {row._2} {row._4}")
    }
}

[test(description = "exact folding of special values: x - x is +0 but -0 rounding downward, 0/0 a positive NaN, x/0 an infinity of the quotient's sign, a NaN unordered with itself, a truncation toward zero, a value past 63 bits only for an unsigned target (IEEE 754 6.3, 7.2; C11 6.3.1.4p1)")]
def test_special_values(t : T?) {
    let one = c_float_exact("1.0", "double", C_ROUND_NEAREST)
    let zero = c_float_exact("0.0", "double", C_ROUND_NEAREST)
    t |> equal(c_float_text(c_float_sum(one, one, true, C_ROUND_NEAREST), "double").neg, false)
    t |> equal(c_float_text(c_float_sum(one, one, true, C_ROUND_DOWN), "double").neg, true)
    let nan = c_float_quotient(zero, zero, "double", C_ROUND_NEAREST)
    t |> equal(c_float_text(nan, "double").text, "nan(0x0)")
    t |> equal(c_float_text(nan, "double").neg, false)
    t |> equal(c_float_compared(nan, nan), 2)
    let inf = c_float_quotient(c_float_negated(one), zero, "double", C_ROUND_NEAREST)
    t |> equal(c_float_text(inf, "double").text, "inf")
    t |> equal(c_float_text(inf, "double").neg, true)
    var i = 0l
    t |> equal(c_float_truncated(c_float_negated(c_float_exact("2.9", "double", C_ROUND_NEAREST)), false, i), true)
    t |> equal(i, -2l)
    let big = c_float_exact("1.8446744073709550e19", "double", C_ROUND_NEAREST)
    t |> equal(c_float_truncated(big, false, i), false)
    t |> equal(c_float_truncated(big, true, i), true)
    t |> equal(uint64(i), 18446744073709549568ul)
    t |> equal(c_float_truncated(c_float_negated(one), true, i), false)
}
