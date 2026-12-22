options gen2

module c_builtins public

require c_runtime/c_exit

//! The GCC builtins with a direct das meaning, as the converter maps them (the shim list,
//! `converter/ARCHITECTURE_EMITTER.md`): the bit counts over das's own `clz`, `ctz` and `popcnt`
//! at the operand's width, which C's `l` and `ll` spellings select through the argument's type,
//! the byte swaps, the sign bit, `__builtin_unreachable` as an abort and `__builtin_prefetch`
//! as nothing but its arguments' evaluation. A count of a zero operand that C leaves undefined
//! (`clz`, `ctz`) gives das's answer.

//! `__builtin_ffs`: one plus the index of the lowest set bit, 0 for 0.
def c_ffs(x : int) : int => x == 0 ? 0 : int(ctz(uint(x))) + 1

def c_ffs(x : int64) : int => x == 0l ? 0 : int(ctz(uint64(x))) + 1

//! `__builtin_ctz`: the trailing zero bits.
def c_ctz(x : uint) : int => int(ctz(x))

def c_ctz(x : uint64) : int => int(ctz(x))

//! `__builtin_clz`: the leading zero bits.
def c_clz(x : uint) : int => int(clz(x))

def c_clz(x : uint64) : int => int(clz(x))

//! `__builtin_popcount`: the set bits.
def c_popcount(x : uint) : int => int(popcnt(x))

def c_popcount(x : uint64) : int => int(popcnt(x))

//! `__builtin_parity`: the set bits modulo 2.
def c_parity(x : uint) : int => int(popcnt(x)) & 1

def c_parity(x : uint64) : int => int(popcnt(x)) & 1

//! `__builtin_clrsb`: the leading bits after the sign bit equal to it; das's `clz` of a zero
//! operand is not the width, so a zero or minus one counts every bit but the sign
def c_clrsb(x : int) : int {
    let rest = uint(x < 0 ? ~x : x)
    return rest == 0u ? 31 : int(clz(rest)) - 1
}

def c_clrsb(x : int64) : int {
    let rest = uint64(x < 0l ? ~x : x)
    return rest == 0ul ? 63 : int(clz(rest)) - 1
}

//! `__builtin_bswap16`, `32` and `64`: the bytes in reverse order.
def c_bswap16(x : uint16) : uint16 => uint16((uint(x) >> 8u) | ((uint(x) & 0xFFu) << 8u))

def c_bswap32(x : uint) : uint => (x >> 24u) | ((x >> 8u) & 0xFF00u) | ((x << 8u) & 0xFF0000u) | (x << 24u)

def c_bswap64(x : uint64) : uint64 => (uint64(c_bswap32(uint(x))) << 32ul) | uint64(c_bswap32(uint(x >> 32ul)))

//! `__builtin_signbit`: 1 when the sign bit of `x` is set (a negative zero included), else 0.
def c_signbit(x : double) : int => int(unsafe(reinterpret<uint64>(x)) >> 63ul)

def c_signbit(x : float) : int => int(unsafe(reinterpret<uint>(x)) >> 31u)

//! `__builtin_copysignf` and `__builtin_copysignl`: the magnitude of `x` with the sign bit of `y`,
//! bit for bit, so a zero's and a NaN's sign and a NaN's payload are C's.
def c_copysign(x, y : double) : double {
    unsafe {
        return reinterpret<double>((reinterpret<uint64>(x) & 0x7FFFFFFFFFFFFFFFul) | (reinterpret<uint64>(y) & 0x8000000000000000ul))
    }
}

def c_copysign(x, y : float) : float {
    unsafe {
        return reinterpret<float>((reinterpret<uint>(x) & 0x7FFFFFFFu) | (reinterpret<uint>(y) & 0x80000000u))
    }
}

//! `fabsf` and `__builtin_fabsf`: `x` with its sign bit clear, bit for bit, a zero's and a NaN's
//! included.
def c_fabs(x : float) : float => unsafe(reinterpret<float>(unsafe(reinterpret<uint>(x)) & 0x7FFFFFFFu))

//! The classifications `__builtin_isinf`, `isfinite`, `isnan` and `isnormal` of a `double` or a
//! `float` (a `long double` is a `double`): 1 or 0 by the exponent and fraction bits, the sign
//! aside, so a negative infinity is infinite and a subnormal neither normal nor zero.
def c_isinf(x : double) : int => (unsafe(reinterpret<uint64>(x)) & 0x7FFFFFFFFFFFFFFFul) == 0x7FF0000000000000ul ? 1 : 0

def c_isinf(x : float) : int => (unsafe(reinterpret<uint>(x)) & 0x7FFFFFFFu) == 0x7F800000u ? 1 : 0

def c_isfinite(x : double) : int => (unsafe(reinterpret<uint64>(x)) & 0x7FF0000000000000ul) != 0x7FF0000000000000ul ? 1 : 0

def c_isfinite(x : float) : int => (unsafe(reinterpret<uint>(x)) & 0x7F800000u) != 0x7F800000u ? 1 : 0

def c_isnan(x : double) : int => (unsafe(reinterpret<uint64>(x)) & 0x7FFFFFFFFFFFFFFFul) > 0x7FF0000000000000ul ? 1 : 0

def c_isnan(x : float) : int => (unsafe(reinterpret<uint>(x)) & 0x7FFFFFFFu) > 0x7F800000u ? 1 : 0

def c_isnormal(x : double) : int {
    let e = unsafe(reinterpret<uint64>(x)) & 0x7FF0000000000000ul
    return e != 0ul && e != 0x7FF0000000000000ul ? 1 : 0
}

def c_isnormal(x : float) : int {
    let e = unsafe(reinterpret<uint>(x)) & 0x7F800000u
    return e != 0u && e != 0x7F800000u ? 1 : 0
}

//! The quiet comparisons `__builtin_isgreater`, `isgreaterequal`, `isless`, `islessequal`,
//! `islessgreater` and `isunordered` of two operands of one floating type (clang converts them
//! to it): 1 or 0, a NaN operand false for the first five and true for `isunordered`.
def c_isgreater(a, b : auto(TT)) : int => a > b ? 1 : 0

def c_isgreaterequal(a, b : auto(TT)) : int => a >= b ? 1 : 0

def c_isless(a, b : auto(TT)) : int => a < b ? 1 : 0

def c_islessequal(a, b : auto(TT)) : int => a <= b ? 1 : 0

def c_islessgreater(a, b : auto(TT)) : int => a < b || a > b ? 1 : 0

def c_isunordered(a, b : auto(TT)) : int => a != a || b != b ? 1 : 0

//! `__builtin_unreachable`: reaching it is undefined in C; the run ends as `abort` ends it.
def c_unreachable {
    c_abort()
}

//! `__builtin_prefetch`: a cache hint, nothing for das to do once its arguments are evaluated;
//! `[sideeffects]` keeps the call, since das drops a call to an empty function and its arguments'
//! effects with it (probes/test_functions.das)
[sideeffects]
def c_prefetch(_addr : auto; _rw : int = 0; _locality : int = 3) {
    pass
}

// an integer operand's low 64 bits in two's complement, and the 64 bits above them: its sign
def private wide_low(x : int8 | int16 | int | int64) : uint64 => uint64(int64(x))

def private wide_low(x : uint8 | uint16 | uint | uint64) : uint64 => uint64(x)

def private wide_high(x : int8 | int16 | int | int64) : uint64 => int64(x) < 0l ? ~0ul : 0ul

def private wide_high(x : uint8 | uint16 | uint | uint64) : uint64 => 0ul

// the high 64 bits of the 128-bit product of `a` and `b`
def private mul_high(a, b : uint64) : uint64 {
    let a_lo = a & 0xFFFFFFFFul
    let a_hi = a >> 32ul
    let b_lo = b & 0xFFFFFFFFul
    let b_hi = b >> 32ul
    let cross = ((a_lo * b_lo) >> 32ul) + ((a_lo * b_hi) & 0xFFFFFFFFul) + ((a_hi * b_lo) & 0xFFFFFFFFul)
    return a_hi * b_hi + ((a_lo * b_hi) >> 32ul) + ((a_hi * b_lo) >> 32ul) + (cross >> 32ul)
}

// the 128-bit value `high:low` stored in `res` cut to its type: true when the cut changed it,
// which is GCC's overflow flag
def private store_wide(low, high : uint64; var res : auto(TR)?) : bool {
    *res = TR(low)
    return wide_low(*res) != low || wide_high(*res) != high
}

//! `__builtin_add_overflow`, `__builtin_sub_overflow` and `__builtin_mul_overflow`, and their
//! typed spellings (`__builtin_sadd_overflow`, `__builtin_umulll_overflow`): the sum, difference
//! or product of `a` and `b` as integers of unbounded width, stored in `res` cut to its type,
//! and whether the stored value differs from it. The three types are any of das's integers,
//! each its own; the exact value is held in 128 bits of two's complement, which the product of
//! two 64-bit operands of either sign fits closely enough to tell.
def c_add_overflow(a : auto(TA); b : auto(TB); var res : auto(TR)?) : bool {
    let low = wide_low(a) + wide_low(b)
    return store_wide(low, wide_high(a) + wide_high(b) + (low < wide_low(a) ? 1ul : 0ul), res)
}

def c_sub_overflow(a : auto(TA); b : auto(TB); var res : auto(TR)?) : bool {
    let low = wide_low(a) - wide_low(b)
    return store_wide(low, wide_high(a) - wide_high(b) - (wide_low(a) < wide_low(b) ? 1ul : 0ul), res)
}

def c_mul_overflow(a : auto(TA); b : auto(TB); var res : auto(TR)?) : bool {
    let low = wide_low(a) * wide_low(b)
    return store_wide(low, mul_high(wide_low(a), wide_low(b)) + wide_high(a) * wide_low(b) + wide_low(a) * wide_high(b), res)
}
