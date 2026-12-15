options gen2
options indenting = 4

module c_floats public

require math
require strings
require daslib/strings_boost

//! A floating constant's value as Dumper A writes it (`ARCHITECTURE_EXPRS.md#c-exprs-floats`), in
//! daslang alone: the literal's exact value rounded to the nearest binary value of its type (ties
//! to even, C11 6.4.4.2 under IEEE 754), and that value printed as the C library's `%a` prints a
//! double. Big unsigned integers are arrays of 32-bit limbs, least significant first.

// `a` without its high zero limbs
def private trimmed(var a : array<uint>) {
    while (!empty(a) && a[length(a) - 1] == 0u) {
        a |> pop()
    }
}

// `a * m + add` into `a`
def private mul_add(var a : array<uint>; m, add : uint) {
    var carry = uint64(add)
    for (a_elem in a) {
        let v = uint64(a_elem) * uint64(m) + carry
        a_elem = uint(v & 0xFFFFFFFFul)
        carry = v >> 32ul
    }
    if (carry != 0ul) {
        a |> push(uint(carry))
    }
}

// the count of significant bits of `a`
def private bit_length(a : array<uint>) : int {
    for (i in range(length(a))) {
        let at = length(a) - 1 - i
        if (a[at] != 0u) {
            var top = a[at]
            var bits = 0
            while (top != 0u) {
                top >>= 1u
                bits++
            }
            return at * 32 + bits
        }
    }
    return 0
}

// bit `k` of `a`
def private bit_at(a : array<uint>; k : int) : bool => k >= 0 && k / 32 < length(a) && ((a[k / 32] >> uint(k % 32)) & 1u) != 0u

// whether any bit of `a` below bit `k` is set
def private any_below(a : array<uint>; k : int) : bool {
    for (i in range(min(k, length(a) * 32))) {
        return true if (bit_at(a, i))
    }
    return false
}

// `a` shifted left by `bits`
def private shifted(a : array<uint>; bits : int) : array<uint> {
    var out : array<uint>
    out |> resize(bits / 32)
    for (i in range(bits / 32)) {
        out[i] = 0u
    }
    let s = uint(bits % 32)
    var carry = 0u
    out |> reserve(length(out) + length(a) + 1)
    for (v in a) {
        out |> push(s == 0u ? v : (v << s) | carry)
        carry = s == 0u ? 0u : v >> (32u - s)
    }
    if (carry != 0u) {
        out |> push(carry)
    }
    trimmed(out)
    return <- out
}

// -1, 0 or 1 as `a` is below, equal to or above `b`
def private compared(a, b : array<uint>) : int {
    let la = bit_length(a)
    let lb = bit_length(b)
    return la < lb ? -1 : 1 if (la != lb)
    for (i in range((la + 31) / 32)) {
        let at = (la + 31) / 32 - 1 - i
        return a[at] < b[at] ? -1 : 1 if (a[at] != b[at])
    }
    return 0
}

// `a - b` into `a`, `b` not above `a`
def private subtract(var a : array<uint>; b : array<uint>) {
    var borrow = 0l
    for (i in range(length(a))) {
        var v = int64(a[i]) - borrow - (i < length(b) ? int64(b[i]) : 0l)
        borrow = v < 0l ? 1l : 0l
        if (v < 0l) {
            v += 4294967296l
        }
        a[i] = uint(v)
    }
    trimmed(a)
}

// bits `[from, from + count)` of `a` as an integer, `count` at most 64
def private bits_of(a : array<uint>; from, count : int) : uint64 {
    var v = 0ul
    for (i in range(count)) {
        if (bit_at(a, from + i)) {
            v |= 1ul << uint64(i)
        }
    }
    return v
}

//! A binary value `m * 2^exp` with `m` below `2^precision`; `inf` past the type's largest.
struct CBinary {
    m : uint64
    exp : int
    inf : bool
}

//! A rounding direction (C11 7.6, `#pragma STDC FENV_ROUND`): to nearest with ties to even, upward,
//! downward, toward zero, to nearest with ties away from zero.
let C_ROUND_NEAREST = 0
let C_ROUND_UP = 1
let C_ROUND_DOWN = 2
let C_ROUND_ZERO = 3
let C_ROUND_AWAY = 4

// whether an inexact magnitude of a value of sign `neg` steps up a unit in direction `mode`, the
// part cut being a half and more (`half`, `rest`) or less
def private steps_up(mode : int; neg, half, rest, odd : bool) : bool {
    if (mode == C_ROUND_UP || mode == C_ROUND_DOWN) {
        return (half || rest) && neg == (mode == C_ROUND_DOWN)
    } elif (mode == C_ROUND_ZERO) {
        return false
    }
    return half && (rest || odd || mode == C_ROUND_AWAY)
}

// the value `q * 2^-t`, plus a little more when `sticky`, of sign `neg`, rounded to `precision` bits
// in direction `mode`, a value below `2^emin` keeping fewer bits (a subnormal); one past the largest
// finite infinite, or the largest finite where the direction rounds toward zero (IEEE 754 7.4)
def private rounded(q : array<uint>; t : int; sticky : bool; precision, emin, emax : int; mode : int = C_ROUND_NEAREST; neg : bool = false) : CBinary {
    let len = bit_length(q)
    let top = len - 1 - t
    let lsb = max(top - (precision - 1), emin - (precision - 1))
    let drop = lsb + t
    var m = 0ul
    var carried = false
    if (drop <= 0) {
        m = bits_of(q, 0, len) << uint64(-drop)
    } else {
        m = bits_of(q, drop, len - drop)
        let half = bit_at(q, drop - 1)
        let rest = sticky || any_below(q, drop - 1)
        if (steps_up(mode, neg, half, rest, (m & 1ul) != 0ul)) {
            m++
            // the rounding carries out of the significand: past `precision` bits, or out of all 64
            carried = m == 0ul || (precision < 64 && m == 1ul << uint64(precision))
        }
    }
    var exp = lsb
    if (carried) {
        m = 1ul << uint64(precision - 1)
        exp++
    }
    let high = m == 0ul ? exp : exp + 63 - int(clz(m))
    if (high > emax && (mode == C_ROUND_ZERO || (mode == C_ROUND_UP && neg) || (mode == C_ROUND_DOWN && !neg))) {
        let full = precision == 64 ? 0xFFFFFFFFFFFFFFFFul : (1ul << uint64(precision)) - 1ul
        return CBinary(m = full, exp = emax - precision + 1)
    }
    return CBinary(m = m, exp = exp, inf = high > emax)
}

// the decimal digits of `text` as a big integer and the count of digits after the point
def private decimal_digits(text : string; var n : array<uint>; var fraction : int&) {
    var after = false
    for (ch in text) {
        if (ch == '.') {
            after = true
        } elif (is_number(ch)) {
            mul_add(n, 10u, uint(ch - '0'))
            fraction += after ? 1 : 0
        }
    }
    trimmed(n)
}

// the decimal exponent past which every value of the types here (an x87 long double's at the
// most, 10^4932 to 10^-4951) is infinity or zero: an exponent beyond it is clamped to it, which
// gives the same rounding at once
let private DECIMAL_REACH = 5200

// the value `n * 10^exponent` rounded as `rounded` says
def private decimal_value(n : array<uint>; exponent : int; precision, emin, emax, mode : int) : CBinary {
    let digits = bit_length(n) * 3 / 10 + 1
    let e10 = clamp(exponent, -DECIMAL_REACH - digits, DECIMAL_REACH - digits)
    if (e10 >= 0) {
        var big := n
        for (_ in range(e10)) {
            mul_add(big, 10u, 0u)
        }
        return rounded(big, 0, false, precision, emin, emax, mode)
    }
    var den : array<uint>
    den |> push(1u)
    for (_ in range(-e10)) {
        mul_add(den, 10u, 0u)
    }
    // the quotient takes 56 or 57 bits: two past the precision decide the rounding, the remainder
    // the rest
    let t = precision + 3 - (bit_length(n) - bit_length(den))
    var num <- t >= 0 ? shifted(n, t) : clone_to_move(n)
    let divisor <- t >= 0 ? clone_to_move(den) : shifted(den, -t)
    var q : array<uint>
    for (i in range(precision + 5)) {
        let j = precision + 4 - i
        var inscope part <- shifted(divisor, j)
        mul_add(q, 2u, 0u)
        if (compared(num, part) >= 0) {
            subtract(num, part)
            if (empty(q)) {
                q |> push(1u)
            } else {
                q[0] |= 1u
            }
        }
    }
    trimmed(q)
    return rounded(q, t, !empty(num), precision, emin, emax, mode)
}

// the value of hex-float significand digits `text` (a point among them) times `2^p` rounded
def private hex_value(text : string; p : int; precision, emin, emax, mode : int) : CBinary {
    var n : array<uint>
    var after = false
    var fraction = 0
    for (ch in text) {
        if (ch == '.') {
            after = true
        } elif (is_hex(ch)) {
            mul_add(n, 16u, uint(is_number(ch) ? ch - '0' : (ch | 0x20) - 'a' + 10))
            fraction += after ? 1 : 0
        }
    }
    trimmed(n)
    let t = 4 * fraction - p
    return t >= 0 ? rounded(n, t, false, precision, emin, emax, mode) : rounded(shifted(n, -t), 0, false, precision, emin, emax, mode)
}

// the decimal exponent after `e` in `text` from `at`, 0 when none
def private exponent_of(text : string; at : int) : int {
    return 0 if (at < 0)
    var sign = 1
    var v = 0
    peek_data(text) $(bytes) {
        for (i in range(at + 1, length(bytes))) {
            let ch = int(bytes[i])
            if (ch == '-') {
                sign = -1
            } elif (is_number(ch) && v < 100000) {
                v = v * 10 + ch - '0'
            }
        }
    }
    return sign * v
}

//! The value of floating constant `spelled` (no suffix) rounded to a binary type of `precision`
//! bits whose normal exponents run from `emin` to `emax` in direction `mode`: a decimal or a
//! hex-float constant.
def c_float_value(spelled : string; precision, emin, emax : int; mode : int = C_ROUND_NEAREST) : CBinary {
    let text = to_lower(spelled)
    if (starts_with(text, "0x")) {
        let p = find(text, "p")
        return hex_value(slice(text, 2, p < 0 ? length(text) : p), exponent_of(text, p), precision, emin, emax, mode)
    }
    let e = find(text, "e")
    var n : array<uint>
    var fraction = 0
    decimal_digits(e < 0 ? text : slice(text, 0, e), n, fraction)
    return decimal_value(n, exponent_of(text, e) - fraction, precision, emin, emax, mode)
}

// the decimal digits of big `a`, most significant first
def private decimal_text(a : array<uint>) : string {
    var rest := a
    var digits : array<uint8>
    while (!empty(rest)) {
        var carry = 0ul
        for (i in range(length(rest))) {
            let at = length(rest) - 1 - i
            let v = (carry << 32ul) | uint64(rest[at])
            rest[at] = uint(v / 10ul)
            carry = v % 10ul
        }
        digits |> push(uint8(int(carry) + '0'))
        trimmed(rest)
    }
    return build_string() $(var w) {
        for (i in range(length(digits))) {
            w |> write_char(int(digits[length(digits) - 1 - i]))
        }
    }
}

//! Binary value `v` as clang's decimal text of it with `digits` significant digits: its exact
//! decimal expansion, cut there and rounded up when the first digit cut is 5 or more, as LLVM's
//! `APFloat::toString` does; the result as digits and a power of ten.
def c_float_decimal(v : CBinary; digits : int) : tuple<text : string; e10 : int> {
    var m : array<uint> <- [uint(v.m & 0xFFFFFFFFul), uint(v.m >> 32ul)]
    trimmed(m)
    var n <- v.exp >= 0 ? shifted(m, v.exp) : clone_to_move(m)
    var e10 = 0
    if (v.exp < 0) {
        for (_ in range(-v.exp)) {
            mul_add(n, 5u, 0u)
        }
        e10 = v.exp
    }
    var text = decimal_text(n)
    if (length(text) > digits) {
        let cut = length(text) - digits
        let up = slice(text, digits, digits + 1) >= "5"
        e10 += cut
        text = slice(text, 0, digits)
        if (up) {
            var big : array<uint>
            var none = 0
            decimal_digits(text, big, none)
            mul_add(big, 1u, 1u)
            text = decimal_text(big)
        }
    }
    return (text = text, e10 = e10)
}

//! Binary value `v` of a double as the C library's `%a` prints it: `0x1.<hex>p<exp>` with trailing
//! zero digits dropped, a subnormal `0x0.<hex>p-1022`, zero `0x0p+0`, `inf` past the largest.
def c_hex_float(v : CBinary) : string {
    return "inf" if (v.inf)
    return "0x0p+0" if (v.m == 0ul)
    let high = v.exp + 63 - int(clz(v.m))
    var lead = "1"
    var frac = 0ul
    var exp = high
    if (high < -1022) {
        lead = "0"
        frac = v.m << uint64(v.exp + 1074)
        exp = -1022
    } else {
        frac = (v.m << uint64(52 - (high - v.exp))) & 0xFFFFFFFFFFFFFul
    }
    var digits = 13
    while (digits > 0 && (frac & 0xFul) == 0ul) {
        frac >>= 4ul
        digits--
    }
    let hex = build_string() $(var w) {
        for (i in range(digits)) {
            let nib = int((frac >> uint64(4 * (digits - 1 - i))) & 0xFul)
            w |> write_char(nib < 10 ? '0' + nib : 'a' + nib - 10)
        }
    }
    let sign = exp < 0 ? "-" : "+"
    return "0x{lead}{empty(hex) ? "" : "."}{hex}p{sign}{abs(exp)}"
}

//! Floating constant `spelled` of C type `kind` (`float`, `double`, `long double` where it is a
//! double, `extended` for linux's x87 `long double`; its suffix gone) as Dumper A writes it: clang's
//! value in the type, rounded in direction `mode`, through clang's decimal text of it (nine digits
//! for a `float`, seventeen for a double, which read back to the same double, twenty-one for x87's),
//! read as a double, as a hex-float.
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-floats")]
def c_float_literal(spelled : string; kind : string; mode : int = C_ROUND_NEAREST) : string {
    let f = c_float_value(spelled, precision_of(kind), emin_of(kind), emax_of(kind), mode)
    return written(f, kind)
}

// the significand bits, least and largest normal exponent of floating kind `kind` (`c_float_literal`'s)
def private precision_of(kind : string) : int => kind == "float" ? 24 : kind == "extended" ? 64 : 53
def private emin_of(kind : string) : int => kind == "float" ? -126 : kind == "extended" ? -16382 : -1022
def private emax_of(kind : string) : int => kind == "float" ? 127 : kind == "extended" ? 16383 : 1023

// positive value `f` of kind `kind` as Dumper A writes it: through clang's decimal text for a
// `float` and an x87 value
def private written(f : CBinary; kind : string) : string {
    return "inf" if (f.inf)
    return c_hex_float(f) if (kind != "float" && kind != "extended")
    let dec = c_float_decimal(f, kind == "float" ? 9 : 21)
    return c_hex_float(c_float_value("{dec.text}e{dec.e10}", 53, -1022, 1023))
}

//! A floating value clang's evaluator folds, exact: `m * 2^e` of sign `neg` (`m` empty for a zero),
//! or an infinity, or a NaN.
struct CFloatValue {
    m : array<uint>
    e : int
    neg : bool
    inf : bool
    nan : bool
}

// binary value `b` of sign `neg` as an exact value
def private exact_of(b : CBinary; neg : bool) : CFloatValue {
    var v = CFloatValue(e = b.exp, neg = neg, inf = b.inf)
    if (!b.inf && b.m != 0ul) {
        v.m <- [uint(b.m & 0xFFFFFFFFul), uint(b.m >> 32ul)]
        trimmed(v.m)
    }
    return <- v
}

//! Floating constant `spelled` (no suffix) of kind `kind` (`c_float_literal`'s) rounded in direction
//! `mode`, exact.
def c_float_exact(spelled : string; kind : string; mode : int) : CFloatValue => <- exact_of(c_float_value(spelled, precision_of(kind), emin_of(kind), emax_of(kind), mode), false)

//! The value of double `hex` as a C-IR floating literal spells it (`c_float_text`): `c_hex_float`'s
//! text, `inf` or `nan(0x0)`, after a `-` for a negative one; exact.
def c_float_of_hex(hex : string) : CFloatValue {
    return <- c_float_negated(c_float_of_hex(slice(hex, 1))) if (starts_with(hex, "-"))
    return <- CFloatValue(inf = true) if (hex == "inf")
    return <- CFloatValue(nan = true) if (hex == C_NAN_TEXT)
    return <- exact_of(c_float_value(hex, 53, -1022, 1023), false)
}

//! Exact value `v` rounded to floating kind `kind` in direction `mode` (IEEE 754 4.3).
def c_float_rounded(v : CFloatValue; kind : string; mode : int) : CFloatValue {
    return <- clone_to_move(v) if (v.inf || v.nan || empty(v.m))
    return <- exact_of(rounded(v.m, -v.e, false, precision_of(kind), emin_of(kind), emax_of(kind), mode, v.neg), v.neg)
}

//! Integer `i` (read as unsigned when `unsigned`), exact.
def c_float_of_int(i : int64; unsigned : bool) : CFloatValue {
    let neg = !unsigned && i < 0l
    let u = neg ? 0ul - uint64(i) : uint64(i)
    return <- exact_of(CBinary(m = u), neg)
}

//! `-v`, exact.
def c_float_negated(v : CFloatValue) : CFloatValue {
    var r := v
    r.neg = !v.neg
    return <- r
}

// `a + b`, both magnitudes
def private added(a, b : array<uint>) : array<uint> {
    var out : array<uint>
    var carry = 0ul
    out |> reserve(max(length(a), length(b)) + 1)
    for (i in range(max(length(a), length(b)))) {
        let s = (i < length(a) ? uint64(a[i]) : 0ul) + (i < length(b) ? uint64(b[i]) : 0ul) + carry
        out |> push(uint(s & 0xFFFFFFFFul))
        carry = s >> 32ul
    }
    if (carry != 0ul) {
        out |> push(uint(carry))
    }
    return <- out
}

// `a * b`, both magnitudes
def private multiplied(a, b : array<uint>) : array<uint> {
    var out : array<uint>
    out |> resize(length(a) + length(b) + 1)
    for (i in range(length(a))) {
        var carry = 0ul
        for (j in range(length(b))) {
            let s = uint64(a[i]) * uint64(b[j]) + uint64(out[i + j]) + carry
            out[i + j] = uint(s & 0xFFFFFFFFul)
            carry = s >> 32ul
        }
        var k = i + length(b)
        while (carry != 0ul) {
            let s = uint64(out[k]) + carry
            out[k] = uint(s & 0xFFFFFFFFul)
            carry = s >> 32ul
            k++
        }
    }
    trimmed(out)
    return <- out
}

// a NaN clang's evaluator makes for an invalid operation: positive
def private invalid() : CFloatValue => CFloatValue(nan = true)

// a zero of sign `neg`
def private zero_of(neg : bool) : CFloatValue => CFloatValue(neg = neg)

//! `a + b` (`a - b` when `subtract`), exact; an exact zero sum is `-0` only rounding downward or
//! of two negative zeros (IEEE 754 6.3).
def c_float_sum(a, b : CFloatValue; subtract : bool; mode : int) : CFloatValue {
    let bneg = subtract ? !b.neg : b.neg
    return <- clone_to_move(a.nan ? a : b) if (a.nan || b.nan)
    if (a.inf || b.inf) {
        return <- invalid() if (a.inf && b.inf && a.neg != bneg)
        return <- CFloatValue(inf = true, neg = a.inf ? a.neg : bneg)
    }
    let e = min(a.e, b.e)
    var x <- shifted(a.m, empty(a.m) ? 0 : a.e - e)
    var y <- shifted(b.m, empty(b.m) ? 0 : b.e - e)
    if (a.neg == bneg) {
        return <- CFloatValue(m <- added(x, y), e = e, neg = a.neg) if (!empty(x) || !empty(y))
        return <- zero_of(a.neg)
    }
    let c = compared(x, y)
    return <- zero_of(mode == C_ROUND_DOWN) if (c == 0)
    if (c > 0) {
        subtract(x, y)
        return <- CFloatValue(m <- x, e = e, neg = a.neg)
    }
    subtract(y, x)
    return <- CFloatValue(m <- y, e = e, neg = bneg)
}

//! `a * b`, exact.
def c_float_product(a, b : CFloatValue) : CFloatValue {
    let neg = a.neg != b.neg
    return <- clone_to_move(a.nan ? a : b) if (a.nan || b.nan)
    if (a.inf || b.inf) {
        return <- invalid() if ((!a.inf && empty(a.m)) || (!b.inf && empty(b.m)))
        return <- CFloatValue(inf = true, neg = neg)
    }
    return <- zero_of(neg) if (empty(a.m) || empty(b.m))
    return <- CFloatValue(m <- multiplied(a.m, b.m), e = a.e + b.e, neg = neg)
}

//! `a / b` rounded to floating kind `kind` in direction `mode`.
def c_float_quotient(a, b : CFloatValue; kind : string; mode : int) : CFloatValue {
    let neg = a.neg != b.neg
    return <- clone_to_move(a.nan ? a : b) if (a.nan || b.nan)
    if (a.inf) {
        return <- b.inf ? invalid() : CFloatValue(inf = true, neg = neg)
    }
    return <- zero_of(neg) if (b.inf)
    if (empty(b.m)) {
        return <- empty(a.m) ? invalid() : CFloatValue(inf = true, neg = neg)
    }
    return <- zero_of(neg) if (empty(a.m))
    // the quotient takes three bits past the precision, the remainder the rest
    let precision = precision_of(kind)
    let k = max(0, precision + 3 - (bit_length(a.m) - bit_length(b.m)) + 1)
    var num <- shifted(a.m, k)
    let count = bit_length(num) - bit_length(b.m) + 1
    var q : array<uint>
    for (i in range(count)) {
        var inscope part <- shifted(b.m, count - 1 - i)
        mul_add(q, 2u, 0u)
        if (compared(num, part) >= 0) {
            subtract(num, part)
            if (empty(q)) {
                q |> push(1u)
            } else {
                q[0] |= 1u
            }
        }
    }
    trimmed(q)
    let t = k - (a.e - b.e)
    return <- exact_of(rounded(q, t, !empty(num), precision, emin_of(kind), emax_of(kind), mode, neg), neg)
}

//! -1, 0 or 1 as `a` is below, equal to or above `b`; 2 when either is a NaN (unordered).
def c_float_compared(a, b : CFloatValue) : int {
    return 2 if (a.nan || b.nan)
    let az = !a.inf && empty(a.m)
    let bz = !b.inf && empty(b.m)
    return 0 if (az && bz)
    let an = a.neg && !az
    let bn = b.neg && !bz
    return an ? -1 : 1 if (an != bn)
    var mag = 0
    if (a.inf || b.inf) {
        mag = a.inf && b.inf ? 0 : a.inf ? 1 : -1
    } else {
        let e = min(a.e, b.e)
        mag = compared(shifted(a.m, az ? 0 : a.e - e), shifted(b.m, bz ? 0 : b.e - e))
    }
    return an ? -mag : mag
}

//! Whether `v` is nonzero (a NaN is), as `!` and a conversion to `_Bool` read it.
def c_float_nonzero(v : CFloatValue) : bool => v.nan || v.inf || !empty(v.m)

//! `v` truncated toward zero (C11 6.3.1.4p1) into `i`, its bits for an `unsigned` target; false for
//! an infinity, a NaN, a value past 63 bits (64 for an `unsigned` target) and a negative value no
//! `unsigned` target holds.
def c_float_truncated(v : CFloatValue; unsigned : bool; var i : int64&) : bool {
    return false if (v.nan || v.inf)
    var u = 0ul
    if (!empty(v.m)) {
        let whole <- v.e >= 0 ? shifted(v.m, v.e) : bits_above(v.m, -v.e)
        return false if (bit_length(whole) > (unsigned ? 64 : 63) || (unsigned && v.neg && !empty(whole)))
        u = bits_of(whole, 0, 64)
    }
    i = v.neg ? -int64(u) : int64(u)
    return true
}

// the bits of `a` from bit `k` up, as an integer
def private bits_above(a : array<uint>; k : int) : array<uint> {
    var out : array<uint>
    let len = bit_length(a)
    out |> reserve((len - k) / 32 + 1)
    for (i in range(k, len)) {
        if (bit_at(a, i)) {
            let at = (i - k) / 32
            while (length(out) <= at) {
                out |> push(0u)
            }
            out[at] |= 1u << uint((i - k) % 32)
        }
    }
    return <- out
}

//! The C-IR spelling of a quiet NaN of payload zero, the only NaN a fold makes (`docs/c-ir-spec.md`,
//! `float_lit`).
let C_NAN_TEXT = "nan(0x0)"

//! Value `v`, rounded to floating kind `kind` already, as a C-IR floating literal spells its magnitude
//! (`c_float_literal`'s text) and its sign: `inf` for an infinity, `C_NAN_TEXT` for a NaN.
def c_float_text(v : CFloatValue; kind : string) : tuple<text : string; neg : bool> {
    return (text = C_NAN_TEXT, neg = v.neg) if (v.nan)
    return (text = "inf", neg = v.neg) if (v.inf)
    return (text = "0x0p+0", neg = v.neg) if (empty(v.m))
    let len = bit_length(v.m)
    let m = bits_of(v.m, 0, len)
    return (text = written(CBinary(m = m, exp = v.e), kind), neg = v.neg)
}

//! The integer value of hex-float `hex` (as `c_float_text` writes it, after a `-` for a negative one)
//! truncated toward zero, into `v`; false for an infinity, a NaN and a value past 63 bits.
def c_float_integer(hex : string; var v : int64&) : bool {
    if (starts_with(hex, "-")) {
        return false if (!c_float_integer(slice(hex, 1), v))
        v = -v
        return true
    }
    let at_p = find(hex, "p")
    return false if (at_p < 0)
    let digits = slice(hex, 2, at_p)
    let dot = find(digits, ".")
    let fraction = dot < 0 ? 0 : length(digits) - dot - 1
    var m = 0ul
    for (ch in replace(digits, ".", "")) {
        m = (m << 4ul) | uint64(is_number(ch) ? ch - '0' : (ch | 0x20) - 'a' + 10)
    }
    let exponent = slice(hex, at_p + 1)
    let negative = starts_with(exponent, "-")
    let magnitude = to_int(negative || starts_with(exponent, "+") ? slice(exponent, 1) : exponent)
    let shift = (negative ? -magnitude : magnitude) - 4 * fraction
    if (shift >= 0) {
        return false if (shift > 62 || (m >> uint64(63 - shift)) != 0ul)
        v = int64(m << uint64(shift))
    } else {
        v = -shift >= 64 ? 0l : int64(m >> uint64(-shift))
    }
    return true
}

