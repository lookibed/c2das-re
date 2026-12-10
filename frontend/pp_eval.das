options gen2
options indenting = 4

module pp_eval public

require strings
require daslib/strings_boost
require daslib/fio
require pp_lexer
require c_defines

//! A token of an `#if` line as the evaluator reads it: its kind, its symbol (an identifier's) and its
//! spelling, `len` bytes from `at` of the line's text.
struct PpEvalToken {
    kind : int
    sym : int
    at : int
    len : int
    expanded_defined : bool  //!< a `defined` a macro expansion produced where clang warns of it once its operand is read
}

//! The facts of the target a constant's value depends on, read off the dialect's predefined macros
//! (`__CHAR_UNSIGNED__`, `__WCHAR_UNSIGNED__`, `__WCHAR_WIDTH__`, `__INT_WIDTH__`; `_M_X64`,
//! `_M_IX86` or `_M_ARM64`, which clang's Microsoft targets alone define, for the Microsoft
//! extensions clang turns on there).
struct PpEvalTarget {
    char_unsigned : bool
    wchar_unsigned : bool
    wchar_width : int
    int_width : int
    ms_extensions : bool
}

//! What the evaluator asks the directive layer: whether a name is defined (a macro or a builtin
//! name), whether a query's name is still the builtin (an `#undef` removes it), and whether
//! `__has_include` or `__has_include_next` find their file, and the size of `__has_embed`'s (-1:
//! none, the size clamped to `int`); `next_start` tells it a
//! `__has_include_next` at token `first` is read, before its operand, where clang warns of a search
//! from the include path's start.
enum PpEvalAsk {
    defined
    builtin
    has_include
    has_include_next
    has_embed
    next_start
}

//! A diagnostic of the evaluator at token `token` of the line, -1 for the directive itself.
struct PpEvalDiag {
    error : bool
    token : int
    what : string
    past : bool     //!< placed just past `token`, as clang places the end of a token
    shift : int     //!< placed this many bytes of its spelling past `token`'s first, as clang places an escape's
}

//! A diagnostic of an escape sequence `pp_read_escape` read: at byte `at` of the literal - the
//! escape's backslash, a UCN name's first byte - an error or a warning, and whether clang's literal
//! parser marks the literal failed for it (`drops`), which a `#line` name and an `#if` constant
//! answer by dropping the literal.
struct PpEscapeDiag {
    at : int
    error : bool
    drops : bool
    what : string
}

//! An escape sequence read (`pp_read_escape`): its value, a code point for a UCN (`ucn`), and the
//! byte after it; `failed` for a UCN clang refuses, which gives no character.
struct PpEscape {
    value : uint64
    next : int
    ucn : bool
    failed : bool
}

//! The answers of the feature queries of one dialect (`__has_builtin`, `__has_attribute`, ...), as
//! the pinned clang gives them: `"<query> <operand>"` to the value; a query not listed answers 0.
struct PpFeatures {
    answers : table<string; int64>
}

//! The evaluator's state: the line it reads, the diagnostics of its last run, the target and the
//! dialect's feature table. The directive layer fills `toks` and `text` before each run.
struct PpEval {
    toks : array<PpEvalToken>
    text : array<uint8>
    diags : array<PpEvalDiag>
    target : PpEvalTarget
    features : PpFeatures
    pos : int
    in_text : bool      //!< a query in the text (`pp_eval_query`), whose line's end leaves no `#if` operand missing
}

//! The answer of one `#if` or `#elif`: its value, and `failed` when an error makes clang skip the
//! group whatever the value.
struct PpEvalResult {
    value : bool
    failed : bool
}

// an intmax_t or uintmax_t value: the 64 bits and the signedness
struct private PpValue {
    bits : uint64
    unsigned : bool
}

let private SIGN_BIT = 0x8000000000000000ul

let private FEATURE_EXT = "_features.defs"

//! The file of the feature-query table of `dialect`, beside its predefined-macro table.
def features_path(dialect : string) : string => path_join(dir_name(predefined_path(dialect)), dialect + FEATURE_EXT)

//! The table text `text` read: a line `<query> <operand> <value>`, an empty line and a line starting
//! with `#` skipped. `error` names `path` and the first line that is no entry, or that repeats one.
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-features")]
def parse_features(text, path : string; var error : string&) : PpFeatures {
    var features : PpFeatures
    for (line, line_no in split(text, "\n"), count(1)) {
        if (empty(line) || line |> starts_with("#")) {
            continue
        }
        var inscope parts <- split(line, " ")
        var value = 0l
        let ok = length(parts) == 3 && !empty(parts[0]) && !empty(parts[1]) && is_integer(parts[2])
        if (ok) {
            value = to_int64(parts[2])
        }
        let key = "{parts[0]} {length(parts) > 1 ? parts[1] : ""}"
        if (!ok || key_exists(features.answers, key)) {
            error = "{path}:{line_no}: `{line}` is no entry `<query> <operand> <value>`, or repeats one"
            return <- features
        }
        features.answers |> insert(key, value)
    }
    return <- features
}

def private is_integer(s : string) : bool {
    for (c, i in s, count()) {
        return false if (!(is_number(c) || (i == 0 && c == '-' && length(s) > 1)))
    }
    return !empty(s)
}

//! The feature table file `path` (`parse_features`); `error` names a missing file.
def read_features(path : string; var error : string&) : PpFeatures {
    if (!fexist(path)) {
        error = "{path}: no such feature-query table"
        return <- PpFeatures()
    }
    return <- parse_features(fread(path), path, error)
}

//! The target facts the first `count` predefined entries state (`parse_define`'s; -1: every entry);
//! an entry missing leaves the default, the x86-64 Linux one with a signed `char`.
def pp_eval_target(predefines : array<string>; count : int = -1) : PpEvalTarget {
    var target = PpEvalTarget(wchar_width = 32, int_width = 32)
    var parsed : Define
    for (at in range(count < 0 || count > length(predefines) ? length(predefines) : count)) {
        let entry = predefines[at]
        if (!parse_define(entry, parsed)) {
            continue
        }
        if (parsed.name == "__CHAR_UNSIGNED__") {
            target.char_unsigned = true
        } elif (parsed.name == "__WCHAR_UNSIGNED__") {
            target.wchar_unsigned = true
        } elif (parsed.name == "__WCHAR_WIDTH__") {
            target.wchar_width = to_int(parsed.value)
        } elif (parsed.name == "__INT_WIDTH__") {
            target.int_width = to_int(parsed.value)
        } elif (parsed.name == "_M_X64" || parsed.name == "_M_IX86" || parsed.name == "_M_ARM64") {
            target.ms_extensions = true
        }
    }
    return target
}

// Reading the line

def private at_end(ev : PpEval) : bool => ev.pos >= length(ev.toks)

def private peek_kind(ev : PpEval) : int => ev.pos < length(ev.toks) ? ev.toks[ev.pos].kind : int(PpTok.EOF)

def private spelling(ev : PpEval; i : int) : string => slice_bytes(ev, ev.toks[i].at, ev.toks[i].len)

def private slice_bytes(ev : PpEval; at, len : int) : string {
    return build_string() $(var out) {
        for (j in range(at, at + len)) {
            out |> write_char(int(ev.text[j]))
        }
    }
}

def private spelled_is(ev : PpEval; i : int; s : string) : bool {
    let t & = unsafe(ev.toks[i])
    return false if (t.len != length(s))
    var same = true
    peek_data(s) $(chars) {
        for (j in range(t.len)) {
            same = same && ev.text[t.at + j] == chars[j]
        }
    }
    return same
}

def private byte_at(ev : PpEval; i, j : int) : int => j < ev.toks[i].len ? int(ev.text[ev.toks[i].at + j]) : 0

def private fail(var ev : PpEval; token : int; what : string) : bool {
    ev.diags |> push(PpEvalDiag(error = true, token = token, what = what))
    return false
}

// an error `shift` bytes into the spelling of token `token`, as clang places one in a number
def private fail_at(var ev : PpEval; token, shift : int; what : string) : bool {
    ev.diags |> push(PpEvalDiag(error = true, token = token, what = what, shift = shift))
    return false
}

def private warn(var ev : PpEval; token : int; what : string) {
    ev.diags |> push(PpEvalDiag(error = false, token = token, what = what))
}

// an error at the line's end, where a query clang reads takes the end as its token: the operand it
// leaves missing is clang's second error there
def private fail_at_end(var ev : PpEval; what : string) : bool {
    fail(ev, -1, what)
    return ev.in_text ? false : fail(ev, -1, "expected value in expression")
}

def private here(ev : PpEval) : int => ev.pos < length(ev.toks) ? ev.pos : -1

def private signed_value(v : int64) : PpValue => PpValue(bits = uint64(v), unsigned = false)

def private is_negative(v : PpValue) : bool => !v.unsigned && (v.bits & SIGN_BIT) != 0ul

def private as_signed(v : PpValue) : int64 => int64(v.bits)

// `u` in decimal digits: a uint64 interpolates as hex
def private decimal(u : uint64) : string {
    var digits : array<int>
    var rest = u
    while (true) {
        digits |> push(int(rest % 10ul) + '0')
        rest /= 10ul
        break if (rest == 0ul)
    }
    return build_string() $(var out) {
        for (i in range(length(digits))) {
            out |> write_char(digits[length(digits) - 1 - i])
        }
    }
}

def private value_text(v : PpValue) : string => v.unsigned ? decimal(v.bits) : "{int64(v.bits)}"

// Integer constants

def private digit_value(c : int) : int {
    return c - '0' if (is_number(c))
    return c - 'a' + 10 if (c >= 'a' && c <= 'f')
    return c - 'A' + 10 if (c >= 'A' && c <= 'F')
    return 99
}

//! A pp-number as clang's NumericLiteralParser reads it (`pp_number_read`): clang's error and the
//! byte it sits at, or what the constant is - floating or integer, imaginary, its radix, an
//! integer's value, whether it passed 64 bits, and its suffix.
struct PpNumber {
    //! clang's error, "" when clang takes the number
    error : string
    //! the byte of the spelling the error sits at
    at : int
    floating : bool
    imaginary : bool
    radix : int
    //! an integer's value, its low 64 bits when `too_large`
    value : uint64
    too_large : bool
    unsigned : bool
    //! an integer's count of `l`s: 0, 1 or 2
    longs : int
    //! an integer's `z` suffix, clang's error under C
    size_t : bool
    //! an integer's `wb` suffix, clang's warning under C17
    bit_int : bool
    //! the width of an integer's Microsoft `i8` to `i128` suffix, 0 for none
    ms_width : int
    //! a floating one's suffix: 0 for none, `f`, `l`, `q`, or 16 for `f16`
    float_kind : int
}

// byte `j` of the `len` bytes at `data`, 0 past them
def private nbyte(data : uint8 const?; len, j : int) : int => j < len ? int(unsafe(data[j])) : 0

// `num` with clang's error `what` at byte `at`
def private number_error(var num : PpNumber; at : int; what : string) : PpNumber {
    num.error = what
    num.at = at
    return num
}

// the suffix from byte `at` as clang prints it in an invalid-suffix error
def private suffix_text(data : uint8 const?; len, at : int) : string => pp_printable_name(unsafe(data + at), 0, len - at)

// the integer suffix from byte `from` into `num` as clang reads it, false when clang refuses it:
// `u` with one of `l` or `ll` (either case, `lL` not), `z` or `wb`/`WB`, and one imaginary `i` or
// `j`, in any order; under the Microsoft extensions `i8`, `i16`, `i32`, `i64` or `i128` last
def private integer_suffix(data : uint8 const?; len, from : int; ms_extensions : bool; var num : PpNumber) : bool {
    var j = from
    var sized = false
    while (j < len) {
        let c = nbyte(data, len, j)
        let c1 = nbyte(data, len, j + 1)
        if ((c == 'u' || c == 'U') && !num.unsigned) {
            num.unsigned = true
            j++
        } elif ((c == 'l' || c == 'L') && !sized) {
            sized = true
            num.longs = c1 == c ? 2 : 1
            j += num.longs
        } elif ((c == 'z' || c == 'Z') && !sized) {
            sized = true
            num.size_t = true
            j++
        } elif (((c == 'w' && c1 == 'b') || (c == 'W' && c1 == 'B')) && !sized) {
            sized = true
            num.bit_int = true
            j += 2
        } elif ((c == 'i' || c == 'I') && ms_extensions && is_number(c1)) {
            let bits = build_string() $(var w) {
                for (k in range(j + 1, len)) {
                    w |> write_char(nbyte(data, len, k))
                }
            }
            num.ms_width = bits == "8" || bits == "16" || bits == "32" || bits == "64" || bits == "128" ? to_int(bits) : 0
            return !sized && num.ms_width != 0
        } elif ((c == 'i' || c == 'I' || c == 'j' || c == 'J') && !num.imaginary) {
            num.imaginary = true
            j++
        } else {
            return false
        }
    }
    return true
}

// whether a letter `c` is a hex digit that is no decimal one: clang's invalid digit after a decimal
// or octal constant (an `e` or `E` there starts an exponent, read before)
def private is_letter_digit(c : int) : bool => digit_value(c) >= 10 && digit_value(c) < 16

// the floating suffix from byte `from` into `num` as clang reads it, false when clang refuses it: at
// most one of `f`, `l`, `q`, `f16` in either case and at most one imaginary `i` or `j`, in any order
def private floating_suffix(data : uint8 const?; len, from : int; var num : PpNumber) : bool {
    var j = from
    while (j < len) {
        let c = nbyte(data, len, j) | 0x20
        if (c == 'i' || c == 'j') {
            return false if (num.imaginary)
            num.imaginary = true
            j++
        } elif (c == 'f' || c == 'l' || c == 'q') {
            return false if (num.float_kind != 0)
            let f16 = c == 'f' && nbyte(data, len, j + 1) == '1' && nbyte(data, len, j + 2) == '6'
            num.float_kind = f16 ? 16 : c
            j += f16 ? 3 : 1
        } else {
            return false
        }
    }
    return true
}

// the floating constant whose digits in `radix` (10 or 16) end at byte `from`, a `.` or an
// exponent there, read into `num`: clang's errors at the byte clang places each - a hex one with no
// digit or no exponent, an exponent with no digits, a suffix it does not take
def private floating_read(data : uint8 const?; len, from, radix : int; var num : PpNumber) : PpNumber {
    num.floating = true
    var j = from
    if (nbyte(data, len, j) == '.') {
        j++
        while (j < len && digit_value(nbyte(data, len, j)) < radix) {
            j++
        }
    }
    if (radix == 16 && from == 2 && j <= from + 1) {
        return number_error(num, j, "hexadecimal floating constant requires a significand")
    }
    let c = nbyte(data, len, j)
    if (radix == 16 ? (c == 'p' || c == 'P') : (c == 'e' || c == 'E')) {
        let exponent = j
        j += nbyte(data, len, j + 1) == '+' || nbyte(data, len, j + 1) == '-' ? 2 : 1
        if (!is_number(nbyte(data, len, j))) {
            return number_error(num, exponent, "exponent has no digits")
        }
        while (is_number(nbyte(data, len, j))) {
            j++
        }
    } elif (radix == 16) {
        return number_error(num, j, "hexadecimal floating constant requires an exponent")
    }
    if (!floating_suffix(data, len, j, num)) {
        return number_error(num, j, "invalid suffix '{suffix_text(data, len, j)}' on floating constant")
    }
    return num
}

// the radix of the pp-number at `data` and the byte its digits start at: hex after `0x`, binary
// after `0b` before a 0 or 1, octal after `0o` before an octal digit or after `0`, else decimal
def private number_base(data : uint8 const?; len : int) : int2 {
    let c1 = nbyte(data, len, 1)
    let c2 = nbyte(data, len, 2)
    return int2(10, 0) if (nbyte(data, len, 0) != '0')
    return int2(16, 2) if ((c1 == 'x' || c1 == 'X') && (digit_value(c2) < 16 || c2 == '.'))
    return int2(2, 2) if ((c1 == 'b' || c1 == 'B') && (c2 == '0' || c2 == '1'))
    return int2(8, 2) if ((c1 == 'o' || c1 == 'O') && c2 >= '0' && c2 <= '7')
    return int2(8, 0)
}

//! The pp-number spelled by the `len` bytes at `data` as clang's NumericLiteralParser reads it
//! (C11 6.4.4.1, 6.4.4.2): decimal, octal after `0` or `0o`, hex after `0x` and the binary `0b`
//! clang takes under gnu17; a `.` or an exponent makes it floating. The one reader of a number's
//! bytes: the `#if` evaluator's and the C token reader's.
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-literals")]
def pp_number_read(data : uint8 const?; len : int; ms_extensions : bool) : PpNumber {
    let base = number_base(data, len)
    var num = PpNumber(radix = base.x)
    var j = base.y
    let digits_from = j
    while (j < len && digit_value(nbyte(data, len, j)) < (num.radix == 10 || num.radix == 8 ? 10 : 16)) {
        j++
    }
    let c = nbyte(data, len, j)
    if (j < len && num.radix != 2 && (c == '.' || (num.radix == 16 ? (c == 'p' || c == 'P') : (c == 'e' || c == 'E')))) {
        num.radix = num.radix == 16 ? 16 : 10
        return floating_read(data, len, j, num.radix, num)
    }
    let digits_end = j
    let kind = num.radix == 2 ? "binary" : num.radix == 8 ? "octal" : "decimal"
    for (k in range(digits_from, digits_end)) {
        let d = digit_value(nbyte(data, len, k))
        if (d >= num.radix) {
            return number_error(num, k, "invalid digit '{to_char(nbyte(data, len, k))}' in {kind} constant")
        }
        num.too_large ||= num.value > (0xFFFFFFFFFFFFFFFFul - uint64(d)) / uint64(num.radix)
        num.value = num.value * uint64(num.radix) + uint64(d)
    }
    if (num.radix != 16 && j < len && is_letter_digit(c)) {
        return number_error(num, j, "invalid digit '{to_char(c)}' in {kind} constant")
    }
    if (!integer_suffix(data, len, digits_end, ms_extensions, num)) {
        return number_error(num, digits_end, "invalid suffix '{suffix_text(data, len, digits_end)}' on integer constant")
    }
    return num
}

// the pp-number `i` as an integer constant of a preprocessor expression (`pp_number_read`): a
// floating or an imaginary constant is an error; a decimal one read as unsigned warns only when
// `live`
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-literals")]
def private number_value(var ev : PpEval; i : int; var v : PpValue; live : bool) : bool {
    let num = pp_number_read(unsafe(addr(ev.text[ev.toks[i].at])), ev.toks[i].len, ev.target.ms_extensions)
    return fail_at(ev, i, num.at, num.error) if (!empty(num.error))
    return fail(ev, i, "floating point literal in preprocessor expression") if (num.floating || num.imaginary)
    if (num.size_t) {
        ev.diags |> push(PpEvalDiag(error = true, token = i, what = "'size_t' suffix for literals is a C++23 feature"))
    } elif (num.bit_int) {
        warn(ev, i, "'_BitInt' suffix for literals is a C23 extension")
    }
    if (num.too_large) {
        ev.diags |> push(PpEvalDiag(error = true, token = i, what = "integer literal is too large to be represented in any integer type"))
    }
    v = PpValue(bits = num.value, unsigned = num.unsigned || num.too_large)
    if (!v.unsigned && (num.value & SIGN_BIT) != 0ul) {
        if (num.radix == 10 && live) {
            warn(ev, i, "integer literal is too large to be represented in a signed integer type, interpreting as unsigned")
        }
        v.unsigned = true
    }
    return true
}

// Character constants

// one code point of the literal's bytes from `j`, UTF-8 decoded: the value and the next byte
def private utf8_at(ev : PpEval; i, j : int) : int2 {
    let b = byte_at(ev, i, j)
    return int2(b, j + 1) if (b < 0x80)
    let count = b >= 0xF0 ? 3 : b >= 0xE0 ? 2 : 1
    var cp = b & (0x3F >> count)
    for (k in range(1, count + 1)) {
        cp = (cp << 6) | (byte_at(ev, i, j + k) & 0x3F)
    }
    return int2(cp, j + count + 1)
}

// clang's diagnostic of the escape at `at` into `diags`; false, so a reader can return it
def private escape_diag(var diags : array<PpEscapeDiag>; at : int; error, drops : bool; what : string) : bool {
    diags |> push(PpEscapeDiag(at = at, error = error, drops = drops, what = what))
    return false
}

// the escape's letter `e` as clang's unknown-escape warning prints it: a printable ASCII byte as
// itself, any other as `x` and the hex of its value as a signed char widened to 32 bits
def private unknown_escape_text(e : int) : string {
    return to_char(e) if (e >= 0x20 && e < 0x7F)
    let widened = e >= 0x80 ? uint(e) | 0xFFFFFF00u : uint(e)
    return "x{fmt(":X", widened)}"
}

// the digits of a delimited escape (`delimited_digits`): their value, the byte after the `}`, whether
// a `}` closed them, a digit of another radix was met, a digit shifted bits out of 32, and how many
// digits, valid or not, there were
struct private Delimited {
    value : uint
    next : int
    closed : bool
    bad : bool
    over : bool
    count : int
}

// the hex (`radix` 16) or octal (8) digits of a delimited escape at `at` from `from`, past its `{`,
// to the `}` before `stop`; a digit of neither radix is clang's error, which drops the literal
def private delimited_digits(p : uint8 const?; at, from, stop, radix : int; var diags : array<PpEscapeDiag>) : Delimited {
    var r = Delimited(next = from)
    let bits = uint(radix == 16 ? 4 : 3)
    while (r.next < stop) {
        let c = int(unsafe(p[r.next]))
        r.next++
        if (c == '}') {
            r.closed = true
            return r
        }
        r.count++
        let d = digit_value(c)
        if (d >= radix) {
            r.bad = true
            escape_diag(diags, at, true, true, "invalid digit '{to_char(c)}' in escape sequence")
            continue
        }
        r.over ||= (r.value >> (32u - bits)) != 0u
        r.value = (r.value << bits) | uint(d)
    }
    return r
}

// a UCN escape `\u`, `\U`, `\u{...}` or `\N{...}` at `at` before `stop`, as clang's
// ProcessUCNEscape reads one in a literal: its code point, or its error - every one drops the literal
[arch(at="ARCHITECTURE_UCN.md#pp-ucn-names")]
def private ucn_escape(p : uint8 const?; at, stop : int; var diags : array<PpEscapeDiag>) : PpEscape {
    let e = int(unsafe(p[at + 1]))
    var r = PpEscape(next = at + 2, ucn = true, failed = true)
    if (e == 'N') {
        if (r.next >= stop || int(unsafe(p[r.next])) != '{') {
            escape_diag(diags, at, true, true, "expected '\{' after '\\N' escape sequence")
            return r
        }
        var close = r.next + 1
        while (close < stop && int(unsafe(p[close])) != '}' && int(unsafe(p[close])) != '\n' && int(unsafe(p[close])) != '\r') {
            close++
        }
        if (close >= stop || close == r.next + 1) {
            escape_diag(diags, at, true, true, close >= stop ? "incomplete universal character name" : "delimited escape sequence cannot be empty")
            r.next = close >= stop ? stop : close + 1
            return r
        }
        r.next = close + 1
        let cp = pp_ucn_name(p, at + 3, close)
        if (cp < 0) {
            escape_diag(diags, at + 3, true, true, "'{pp_printable_name(p, at + 3, close)}' is not a valid Unicode character name")
            return r
        }
        r.value = uint64(cp)
    } elif (e == 'u' && r.next < stop && int(unsafe(p[r.next])) == '{') {
        let d = delimited_digits(p, at, r.next + 1, stop, 16, diags)
        r.next = d.next
        if (d.over) {
            escape_diag(diags, at, true, true, "hex escape sequence out of range")
            return r
        }
        if (!d.closed) {
            escape_diag(diags, at, true, true, "expected '\}'")
            return r
        }
        if (d.count == 0) {
            escape_diag(diags, at, true, true, "delimited escape sequence cannot be empty")
            return r
        }
        return r if (d.bad)
        r.value = uint64(d.value)
    } else {
        if (r.next >= stop || digit_value(int(unsafe(p[r.next]))) >= 16) {
            escape_diag(diags, at, true, true, "\\{to_char(e)} used with no following hex digits")
            return r
        }
        let digits = e == 'u' ? 4 : 8
        var value = 0u
        var count = 0
        while (count < digits && r.next < stop && digit_value(int(unsafe(p[r.next]))) < 16) {
            value = (value << 4u) | uint(digit_value(int(unsafe(p[r.next]))))
            r.next++
            count++
        }
        if (count != digits) {
            escape_diag(diags, at, true, true, "incomplete universal character name")
            return r
        }
        r.value = uint64(value)
    }
    let c = r.value
    if ((c >= 0xD800ul && c <= 0xDFFFul) || c > 0x10FFFFul) {
        escape_diag(diags, at, true, true, "invalid universal character")
        return r
    }
    if (c < 0xA0ul && c != 0x24ul && c != 0x40ul && c != 0x60ul) {
        let what = c >= 0x20ul && c < 0x7Ful ? "character '{to_char(int(c))}' cannot be specified by a universal character name" : "universal character name refers to a control character"
        escape_diag(diags, at, true, true, what)
        return r
    }
    r.failed = false
    return r
}

// a `\x` escape at `p[at]`, plain or delimited, as clang's `ProcessCharEscape` reads it (`pp_read_escape`)
def private hex_escape(p : uint8 const?; at, stop : int; wide : uint; dropped : bool; var diags : array<PpEscapeDiag>) : PpEscape {
    var r = PpEscape(next = at + 2)
    if (r.next < stop && int(unsafe(p[r.next])) == '{') {
        let d = delimited_digits(p, at, r.next + 1, stop, 16, diags)
        r.next = d.next
        if (d.count == 0 && d.closed) {
            escape_diag(diags, at, true, true, "delimited escape sequence cannot be empty")
        } elif (!dropped && !d.bad && (d.over || (d.value & ~wide) != 0u)) {
            escape_diag(diags, at, true, true, "hex escape sequence out of range")
        }
        if (!d.closed) {
            escape_diag(diags, at, true, false, "expected '\}'")
        }
        r.value = uint64(d.value & wide)
        return r
    }
    if (r.next >= stop || digit_value(int(unsafe(p[r.next]))) >= 16) {
        escape_diag(diags, at, true, false, "\\x used with no following hex digits")
        return r
    }
    var value = 0u
    var over = false
    while (r.next < stop && digit_value(int(unsafe(p[r.next]))) < 16) {
        over ||= (value & 0xF0000000u) != 0u
        value = (value << 4u) | uint(digit_value(int(unsafe(p[r.next]))))
        r.next++
    }
    if (!dropped && (over || (value & ~wide) != 0u)) {
        escape_diag(diags, at, true, true, "hex escape sequence out of range")
    }
    r.value = uint64(value & wide)
    return r
}

// a `\o\{...\}` escape at `p[at]` as clang's `ProcessCharEscape` reads it (`pp_read_escape`)
def private delimited_octal_escape(p : uint8 const?; at, stop : int; wide : uint; dropped : bool; var diags : array<PpEscapeDiag>) : PpEscape {
    var r = PpEscape(next = at + 2)
    if (r.next >= stop || int(unsafe(p[r.next])) != '{') {
        escape_diag(diags, at, true, true, "expected '\{' after '\\o' escape sequence")
        return r
    }
    if (r.next + 1 < stop && int(unsafe(p[r.next + 1])) == '}') {
        escape_diag(diags, at, true, true, "delimited escape sequence cannot be empty")
    }
    let d = delimited_digits(p, at, r.next + 1, stop, 8, diags)
    r.next = d.next
    if (!dropped && !d.bad && d.count > 0 && (d.over || (d.value & ~wide) != 0u)) {
        escape_diag(diags, at, true, true, "octal escape sequence out of range")
    }
    if (!d.closed) {
        escape_diag(diags, at, true, false, "expected '\}'")
    }
    r.value = uint64(d.value & wide)
    return r
}

//! The escape sequence at `p[at]`, a backslash, of a literal whose characters end before `stop` and
//! are `mask` wide (0xFF a plain one's), as clang's literal parser reads it (C11 6.4.4.4, its
//! delimited and named extensions): its value - a code point for a UCN - and the byte after it, each
//! diagnostic into `diags` at clang's byte. An octal escape past the width, a `\x` with no digit and
//! a delimited one no `}` closes are errors that keep the literal, the value cut to the width; any
//! other error drops it. A hex or a delimited octal escape past the width is no error once the
//! literal is `dropped`, as clang tests its literal's failure there. An unknown escape is its
//! character with clang's warning.
def pp_read_escape(p : uint8 const?; at, stop : int; mask : uint64; dropped : bool; var diags : array<PpEscapeDiag>) : PpEscape {
    let e = at + 1 < stop ? int(unsafe(p[at + 1])) : 0
    var r = PpEscape(next = at + 2)
    let wide = uint(mask & 0xFFFFFFFFul)
    if (e == 'u' || e == 'U' || e == 'N') {
        return ucn_escape(p, at, stop, diags)
    } elif (e == 'x') {
        return hex_escape(p, at, stop, wide, dropped, diags)
    } elif (e >= '0' && e <= '7') {
        var value = uint(e - '0')
        var k = 1
        while (k < 3 && r.next < stop && int(unsafe(p[r.next])) >= '0' && int(unsafe(p[r.next])) <= '7') {
            value = value * 8u + uint(int(unsafe(p[r.next])) - '0')
            r.next++
            k++
        }
        if ((value & ~wide) != 0u) {
            escape_diag(diags, at, true, false, "octal escape sequence out of range")
        }
        r.value = uint64(value & wide)
    } elif (e == 'o') {
        return delimited_octal_escape(p, at, stop, wide, dropped, diags)
    } else {
        let simple = pp_escape_value(e)
        if (simple < 0 && e != '(' && e != '{' && e != '[' && e != '%') {
            escape_diag(diags, at, false, false, "unknown escape sequence '\\{unknown_escape_text(e)}'")
        }
        r.value = uint64(simple >= 0 ? simple : e)
    }
    return r
}

// the code point of the source character at byte `j` of `p`, before `stop`, and its byte count: a
// byte that starts no UTF-8 character is one character of its value, as clang's literal parser reads it
def private source_char(p : uint8 const?; j, stop : int) : int2 {
    let b = int(unsafe(p[j]))
    let size = b < 0xC0 ? 1 : b < 0xE0 ? 2 : b < 0xF0 ? 3 : 4
    return int2(b, 1) if (size == 1 || j + size > stop || !pp_valid_utf8(unsafe(p + j), size))
    var code = b & (0x7F >> size)
    for (k in range(1, size)) {
        code = (code << 6) | (int(unsafe(p[j + k])) & 0x3F)
    }
    return int2(code, size)
}

//! The first error clang's compile gives in the escapes of the character constant or string
//! literal spelled by the `len` bytes at `p` (a raw string holds none), whose `L` characters are
//! `wchar_mask` wide: its byte in the spelling and its text, `what` "" for none. Each escape is read
//! by `pp_read_escape`; a character past the constant's type - a UCN or a UTF-8 one, any past ASCII
//! in a plain one - and a second character in a prefixed constant are clang's errors at the
//! constant's first byte.
[arch(at="ARCHITECTURE_UCN.md#pp-ucn-names")]
def pp_literal_error(p : uint8 const?; len : int; wchar_mask : uint64) : tuple<at : int; what : string> {
    var quote = 0
    while (quote < len && int(unsafe(p[quote])) != '"' && int(unsafe(p[quote])) != '\'') {
        quote++
    }
    return (at = 0, what = "") if (quote >= len || (quote > 0 && int(unsafe(p[quote - 1])) == 'R'))
    let first = quote > 0 ? int(unsafe(p[0])) : 0
    let constant = int(unsafe(p[quote])) == '\''
    let mask = first == 'L' ? wchar_mask : quote == 2 ? 0xFFul : first == 'u' ? 0xFFFFul : first == 'U' ? 0xFFFFFFFFul : 0xFFul
    let too_large = (at = 0, what = "character too large for enclosing character literal type")
    var diags : array<PpEscapeDiag>
    var j = quote + 1
    var count = 0
    while (j < len - 1) {
        count++
        let b = int(unsafe(p[j]))
        if (b != '\\') {
            let ch = source_char(p, j, len - 1)
            return too_large if (constant && (b < 0x80 || ch.y > 1) && (quote == 0 ? b >= 0x80 : uint64(ch.x) > mask))
            j += ch.y
            continue
        }
        let esc = pp_read_escape(p, j, len - 1, mask, false, diags)
        for (d in diags) {
            return (at = d.at, what = d.what) if (d.error)
        }
        if (constant && esc.ucn && !esc.failed && ((quote == 0 && esc.value >= 0x80ul) || esc.value > mask)) {
            return too_large
        }
        diags |> clear()
        j = esc.next
    }
    if (constant && quote > 0 && count > 1) {
        return (at = 0, what = "{first == 'L' ? "wide" : "Unicode"} character literals may not contain multiple characters")
    }
    return (at = 0, what = "")
}

// the escape sequence at byte `j` of the character constant `i` (`pp_read_escape`, its diagnostics
// at their bytes): its value and the byte after it; a UCN past the constant's type is clang's error
// at the constant, and it and an error that drops the literal make `ok` false, the constant read on
// to its end as clang reads it; `dropped` when an earlier escape dropped it
def private read_escape(var ev : PpEval; i, j : int; ordinary : bool; mask : uint64; dropped : bool) : tuple<ok : bool; value : uint64; next : int> {
    var diags : array<PpEscapeDiag>
    let at = ev.toks[i].at
    let esc = pp_read_escape(unsafe(addr(ev.text[at])), j, ev.toks[i].len - 1, mask, dropped, diags)
    var ok = true
    ev.diags |> reserve(length(ev.diags) + length(diags))
    for (d in diags) {
        ev.diags |> push(PpEvalDiag(error = d.error, token = i, what = d.what, shift = d.at))
        ok &&= !d.drops
    }
    return (ok = false, value = 0ul, next = esc.next) if (!ok || esc.failed)
    if (esc.ucn && ((ordinary && esc.value >= 0x80ul) || esc.value > mask)) {
        return (ok = fail(ev, i, "character too large for enclosing character literal type"), value = 0ul, next = esc.next)
    }
    return (ok = true, value = esc.value, next = esc.next)
}

// a character constant as clang's CharLiteralParser reads it (C11 6.4.4.4), then its type's
// width and signedness and the conversion to intmax_t as clang's evaluator gives them
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-literals")]
def private char_value(var ev : PpEval; i : int; var v : PpValue) : bool {
    let n = ev.toks[i].len
    let p = byte_at(ev, i, 0)
    let wide = p == 'L'
    let utf16 = p == 'u'
    let utf32 = p == 'U'
    let ordinary = !wide && !utf16 && !utf32
    let width = ordinary ? 8 : wide ? ev.target.wchar_width : utf16 ? 16 : 32
    let mask = width >= 64 ? 0xFFFFFFFFFFFFFFFFul : (1ul << uint64(width)) - 1ul
    var j = ordinary ? 1 : 2
    var count = 0
    var acc = 0ul
    var too_long = false
    var first = 0ul
    var dropped = false
    while (j < n - 1) {
        var c = 0ul
        var escaped = false
        let b = byte_at(ev, i, j)
        if (b != '\\') {
            let cp = utf8_at(ev, i, j)
            j = cp.y
            if (ordinary && cp.x >= 0x80) {
                return fail(ev, i, "character too large for enclosing character literal type")
            }
            c = uint64(cp.x)
        } else {
            escaped = true
            let esc = read_escape(ev, i, j, ordinary, mask, dropped)
            dropped ||= !esc.ok
            c = esc.value
            j = esc.next
        }
        if (!ordinary && !escaped && c > mask) {
            return fail(ev, i, "character too large for enclosing character literal type")
        }
        if (count == 0) {
            first = c & mask
        }
        too_long ||= (acc >> 24ul) != 0ul
        acc = ((acc << 8ul) | (c & 0xFFul)) & 0xFFFFFFFFul
        count++
    }
    if (count > 1 && !ordinary) {
        return fail(ev, i, "{wide ? "wide" : "Unicode"} character literals may not contain multiple characters")
    }
    if (count > 1 && count != 4) {
        warn(ev, i, "multi-character character constant")
    }
    return false if (dropped)
    if (count > 1 && too_long) {
        warn(ev, i, "character constant too long for its type")
    }
    let multi = count > 1
    let unsigned = ordinary || multi ? ev.target.char_unsigned : wide ? ev.target.wchar_unsigned : true
    v = typed_char_value(multi ? acc : first, multi ? ev.target.int_width : width, unsigned)
    return true
}

// a character constant's `bits` in its type, `width` bits wide and `unsigned` or not, as intmax_t
def private typed_char_value(bits_in : uint64; width : int; unsigned : bool) : PpValue {
    let vmask = width >= 64 ? 0xFFFFFFFFFFFFFFFFul : (1ul << uint64(width)) - 1ul
    var bits = bits_in & vmask
    if (!unsigned && width < 64 && (bits & (1ul << uint64(width - 1))) != 0ul) {
        bits |= ~vmask
    }
    return PpValue(bits = bits, unsigned = unsigned)
}

//! The value of the simple escape `\e` (C11 6.4.4.4, GNU's `\e` among them), -1 for an unknown one.
def pp_escape_value(e : int) : int {
    if (e == 'n') {
        return 10
    } elif (e == 't') {
        return 9
    } elif (e == 'r') {
        return 13
    } elif (e == 'a') {
        return 7
    } elif (e == 'b') {
        return 8
    } elif (e == 'f') {
        return 12
    } elif (e == 'v') {
        return 11
    } elif (e == 'e' || e == 'E') {
        return 27
    } elif (e == '\\' || e == '\'' || e == '"' || e == '?') {
        return e
    }
    return -1
}

// Queries

//! clang's builtin queries the evaluator answers (`Preprocessor::RegisterBuiltinMacros`).
//! `__has_cpp_attribute` is C++'s alone: clang under C has no such builtin, so it reads as a name.
let PP_QUERIES <- ["__has_feature", "__has_extension", "__has_builtin", "__has_constexpr_builtin", "__has_attribute",
                        "__has_c_attribute", "__has_declspec_attribute", "__has_warning", "__has_include", "__has_include_next",
                        "__has_embed", "__is_identifier", "__is_target_arch", "__is_target_vendor", "__is_target_os",
                        "__is_target_environment", "__is_target_variant_os", "__is_target_variant_environment", "__building_module"]

//! the queries whose operand clang reads unexpanded (`EvaluateFeatureLikeBuiltinMacro` without
//! `ExpandArgs`): only the attribute queries and `__has_include` expand theirs
let PP_UNEXPANDED_QUERIES <- ["__has_feature", "__has_extension", "__has_builtin", "__has_constexpr_builtin", "__has_warning",
                              "__is_identifier", "__is_target_arch", "__is_target_vendor", "__is_target_os", "__is_target_environment",
                              "__is_target_variant_os", "__is_target_variant_environment", "__building_module"]

// which builtin query a name spells; "" for none
def private query_of(ev : PpEval; i : int) : string {
    return "" if (ev.toks[i].len < 10 || byte_at(ev, i, 0) != '_' || byte_at(ev, i, 1) != '_')
    for (q in PP_QUERIES) {
        return q if (spelled_is(ev, i, q))
    }
    return ""
}

// `__foo__` read as `foo`, as clang normalizes a feature or attribute name
def private normalized(name : string) : string {
    if (length(name) >= 4 && starts_with(name, "__") && ends_with(name, "__")) {
        return slice(name, 2, length(name) - 2)
    }
    return name
}

// `__has_include ( "name" )` or `( < ... > )`, and `__has_embed`'s same operand: the
// directive layer searches the file. A wrong token in place of the name or the `)`, or an empty
// name, is clang's error that answers 0, the condition standing
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-queries")]
def private include_query(var ev : PpEval; q : string; name_at : int; var v : PpValue; live : bool;
                          ask : block<(what : PpEvalAsk; sym, first, last : int) : int>) : bool {
    if (q == "__has_include_next") {
        invoke(ask, PpEvalAsk.next_start, -1, name_at, name_at)
    }
    if (peek_kind(ev) != int(PpTok.LPAREN)) {
        ev.diags |> push(PpEvalDiag(error = true, token = name_at, what = "missing '(' after '{q}'", past = true))
        return at_end(ev) && !ev.in_text ? fail(ev, -1, "expected value in expression") : false
    }
    ev.pos++
    let first = ev.pos
    var last = -1
    if (peek_kind(ev) == int(PpTok.STRING_LITERAL) && byte_at(ev, ev.pos, 0) == '"') {
        last = ev.pos
        ev.pos++
    } elif (peek_kind(ev) == int(PpTok.LESS)) {
        var k = ev.pos + 1
        while (k < length(ev.toks) && ev.toks[k].kind != int(PpTok.GREATER)) {
            k++
        }
        if (k == length(ev.toks)) {
            return fail_at_end(ev, "expected '>'")
        }
        last = k
        ev.pos = k + 1
    } elif (at_end(ev)) {
        return fail_at_end(ev, "expected \"FILENAME\" or <FILENAME>")
    } else {
        return query_token_error(ev, v, "expected \"FILENAME\" or <FILENAME>")
    }
    var params = PpEmbedParams(ok = true, limit = -1l, offset = -1l)
    if (q == "__has_embed") {
        params = pp_embed_params(ev, true, ask)
        if (!params.ok) {
            return fail(ev, here(ev), "expected value in expression")
        }
    }
    if (peek_kind(ev) != int(PpTok.RPAREN)) {
        ev.diags |> push(PpEvalDiag(error = true, token = first, what = "missing ')' after '{q}'", past = true))
        return eval_value(ev, v, live, ask)
    }
    let close = ev.pos
    ev.pos++
    if (last == first + 1 || (last == first && ev.toks[first].len == 2)) {
        ev.diags |> push(PpEvalDiag(error = true, token = q == "__has_embed" ? first : close, what = "empty filename"))
        v = signed_value(0l)
        return true
    }
    if (q != "__has_embed") {
        v = signed_value(int64(invoke(ask, q == "__has_include" ? PpEvalAsk.has_include : PpEvalAsk.has_include_next, -1, first, last)))
        return true
    }
    v = signed_value(params.unknown > 0 ? 0l : int64(pp_embed_answer(int64(invoke(ask, PpEvalAsk.has_embed, -1, first, last)), params)))
    return true
}

//! `__has_embed`'s answer for a file of `size` bytes (-1: none found) under `params`: 0 for no
//! file, 2 when nothing is left past `clang::offset` and within `limit`, 1 else
[arch(at="ARCHITECTURE_EVAL_EMBED.md#pp-embed-params")]
def pp_embed_answer(size : int64; params : PpEmbedParams) : int {
    return 0 if (size < 0l)
    return pp_embed_size(size, params) == 0l ? 2 : 1
}

//! the bytes of a file of `size` bytes that `params` keep: those past `clang::offset`, at most `limit`
def pp_embed_size(size : int64; params : PpEmbedParams) : int64 {
    var kept = params.offset >= 0l ? (params.offset >= size ? 0l : size - params.offset) : size
    if (params.limit >= 0l && params.limit < kept) {
        kept = params.limit
    }
    return kept
}

//! The parameters of an `#embed` line or a `__has_embed` operand, read as clang's
//! `LexEmbedParameters` reads them: `limit` and `clang::offset` -1 when absent, each token soup the
//! tokens `x` to `y` (exclusive) of the line, `x` -1 when absent; `unknown` counts the parameters
//! clang does not know; `ok` false after an error that drops the directive.
struct PpEmbedParams {
    ok : bool
    limit : int64
    offset : int64
    prefix : int2
    suffix : int2
    if_empty : int2
    unknown : int
}

// an embed parameter's error at the current token, the line's end past the last
def private embed_error(var ev : PpEval; what : string) {
    ev.diags |> push(PpEvalDiag(error = true, token = here(ev), what = what))
}

// clang's ExpectOrDiagAndSkipToEOD: the current token is of `kind`, else the error "expected
// `name`" there and the line read to its end
def private embed_expect(var ev : PpEval; kind : PpTok; name : string) : bool {
    return true if (peek_kind(ev) == int(kind))
    embed_error(ev, "expected {name}")
    ev.pos = length(ev.toks)
    return false
}

// the closing bracket of the opening one `kind`, as clang names it
def private closing_bracket(kind : int) : tuple<kind : int; name : string> {
    return (kind = int(PpTok.RBRACE), name = "'}'") if (kind == int(PpTok.LBRACE))
    return (kind = int(PpTok.RBRACKET), name = "']'") if (kind == int(PpTok.LBRACKET))
    return (kind = int(PpTok.RPAREN), name = "')'")
}

// a parenthesized balanced token soup, the tokens between the parentheses into `soup`
[arch(at="ARCHITECTURE_EVAL_EMBED.md#pp-embed-params")]
def private embed_soup(var ev : PpEval; var soup : int2&) : bool {
    return false if (!embed_expect(ev, PpTok.LPAREN, "'('"))
    ev.pos++
    soup = int2(ev.pos, ev.pos)
    var stack : array<int>
    var waiting = false
    while (!at_end(ev) && (waiting || peek_kind(ev) != int(PpTok.RPAREN))) {
        let kind = peek_kind(ev)
        if (kind == int(PpTok.LPAREN) || kind == int(PpTok.LBRACE) || kind == int(PpTok.LBRACKET)) {
            waiting = waiting || kind == int(PpTok.LPAREN)
            stack |> push(kind)
        } elif (kind == int(PpTok.RPAREN) || kind == int(PpTok.RBRACE) || kind == int(PpTok.RBRACKET)) {
            waiting = waiting && kind != int(PpTok.RPAREN)
            let matching = closing_bracket(empty(stack) ? int(PpTok.LPAREN) : stack[length(stack) - 1])
            if (empty(stack) || kind != matching.kind) {
                embed_error(ev, "expected {matching.name}")
                ev.pos = length(ev.toks)
                return false
            }
            stack |> pop()
        }
        ev.pos++
    }
    soup.y = ev.pos
    return false if (!embed_expect(ev, PpTok.RPAREN, "')'"))
    ev.pos++
    return true
}

// a parenthesized integer expression, `#if`'s grammar from the token after `(` to the first token
// no operator of `?`'s precedence or above continues it; -1 after its error
[arch(at="ARCHITECTURE_EVAL_EMBED.md#pp-embed-params")]
def private embed_integer(var ev : PpEval; ask : block<(what : PpEvalAsk; sym, first, last : int) : int>) : int64 {
    return -1l if (!embed_expect(ev, PpTok.LPAREN, "'('"))
    ev.pos++
    var used_defined = false
    var v : PpValue
    let read = (eval_value(ev, v, true) $(what, sym, first, last) {
        used_defined ||= what == PpEvalAsk.defined
        return invoke(ask, what, sym, first, last)
    } && sub_expr(ev, v, 3, true) $(what, sym, first, last) {
        used_defined ||= what == PpEvalAsk.defined
        return invoke(ask, what, sym, first, last)
    })
    if (!read) {
        ev.pos = length(ev.toks)
        return -1l
    }
    return -1l if (!embed_expect(ev, PpTok.RPAREN, "')'"))
    ev.pos++
    if (used_defined) {
        embed_error(ev, "'defined' cannot appear within this context")
        return -1l
    }
    if (is_negative(v)) {
        embed_error(ev, "invalid value '{value_text(v)}'; must be positive")
        return -1l
    }
    return int64(v.unsigned && (v.bits & SIGN_BIT) != 0ul ? 0x7FFFFFFFFFFFFFFFul : v.bits)
}

//! The embed parameters from `ev.pos` on (`PpEmbedParams`): to the line's end for `#embed`, to the
//! `)` that closes `__has_embed` (`has_embed`); every error in `ev.diags` with clang's text and
//! place, an unknown parameter an error of `#embed` alone.
[arch(at="ARCHITECTURE_EVAL_EMBED.md#pp-embed-params")]
def pp_embed_params(var ev : PpEval; has_embed : bool; ask : block<(what : PpEvalAsk; sym, first, last : int) : int>) : PpEmbedParams {
    var params = PpEmbedParams(ok = false, limit = -1l, offset = -1l, prefix = int2(-1, -1), suffix = int2(-1, -1), if_empty = int2(-1, -1))
    while (!at_end(ev) && !(has_embed && peek_kind(ev) == int(PpTok.RPAREN))) {
        let start = ev.pos
        return params if (!embed_expect(ev, PpTok.IDENTIFIER, "identifier"))
        var name = spelling(ev, ev.pos)
        ev.pos++
        if (peek_kind(ev) == int(PpTok.COLONCOLON)) {
            ev.pos++
            return params if (!embed_expect(ev, PpTok.IDENTIFIER, "identifier"))
            name = "{name}::{spelling(ev, ev.pos)}"
            ev.pos++
        }
        let param = length(name) > 4 && starts_with(name, "__") && ends_with(name, "__") ? slice(name, 2, length(name) - 2) : name
        return params if (!embed_param(ev, params, param, start, has_embed, ask))
    }
    params.ok = true
    return params
}

// the value of the embed parameter `param`, its name read from token `start`, into `params`;
// false after an error that drops the directive
[arch(at="ARCHITECTURE_EVAL_EMBED.md#pp-embed-params")]
def private embed_param(var ev : PpEval; var params : PpEmbedParams; param : string; start : int; has_embed : bool;
                        ask : block<(what : PpEvalAsk; sym, first, last : int) : int>) : bool {
    let twice = "cannot specify parameter '{param}' twice in the same '#embed' directive"
    if (param == "limit" || param == "clang::offset") {
        if ((param == "limit" ? params.limit : params.offset) >= 0l) {
            embed_error(ev, twice)
        }
        let value = embed_integer(ev, ask)
        return false if (value < 0l)
        if (param == "limit") {
            params.limit = value
        } else {
            params.offset = value
        }
        return true
    }
    var soup = int2(-1, -1)
    if (param == "prefix" || param == "suffix" || param == "if_empty") {
        if ((param == "prefix" ? params.prefix : param == "suffix" ? params.suffix : params.if_empty).x >= 0) {
            embed_error(ev, twice)
        }
        return false if (!embed_soup(ev, soup))
        if (param == "prefix") {
            params.prefix = soup
        } elif (param == "suffix") {
            params.suffix = soup
        } else {
            params.if_empty = soup
        }
        return true
    }
    params.unknown++
    return false if (peek_kind(ev) == int(PpTok.LPAREN) && !embed_soup(ev, soup))
    if (!has_embed) {
        ev.diags |> push(PpEvalDiag(error = true, token = start, what = "unknown embed preprocessor parameter '{param}'"))
        return false
    }
    return true
}

// a query's error past its `(`, which leaves the condition standing as in clang: reported, and
// the tokens skipped through the `)` that closes the query; the end of the line first fails it
def private skip_query(var ev : PpEval; error_at : int; what : string) : bool {
    ev.diags |> push(PpEvalDiag(error = true, token = error_at, what = what))
    var depth = 0
    while (!at_end(ev)) {
        let kind = ev.toks[ev.pos].kind
        ev.pos++
        return true if (kind == int(PpTok.RPAREN) && depth == 0)
        depth += kind == int(PpTok.LPAREN) ? 1 : kind == int(PpTok.RPAREN) ? -1 : 0
    }
    return fail_at_end(ev, "unterminated function-like macro invocation")
}

// an include query's error at the current token: reported, the token consumed, the answer 0
def private query_token_error(var ev : PpEval; var v : PpValue; what : string) : bool {
    ev.diags |> push(PpEvalDiag(error = true, token = ev.pos, what = what))
    ev.pos++
    v = signed_value(0l)
    return true
}

// an attribute scope as clang normalizes it: `__gnu__` is `gnu` and `_Clang` is `clang`, no other
def private scope_name(scope : string) : string => scope == "__gnu__" ? "gnu" : scope == "_Clang" ? "clang" : scope

// a feature-like query `q ( name )`, `__has_c_attribute` also `( scope :: name )`, and
// `__has_warning ( "-Wname" )`: the answer of the dialect's table. An error past the `(` gives
// the answer of the name read, 0 for none, as clang does
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-queries")]
def private feature_query(var ev : PpEval; q : string; var v : PpValue) : bool {
    if (peek_kind(ev) != int(PpTok.LPAREN)) {
        return at_end(ev) ? fail_at_end(ev, "missing '(' after '{q}'") : fail(ev, ev.pos, "missing '(' after '{q}'")
    }
    ev.pos++
    if (at_end(ev)) {
        return fail_at_end(ev, "unterminated function-like macro invocation")
    }
    v = signed_value(0l)
    var name = ""
    let first = peek_kind(ev)
    if (q == "__has_warning") {
        if (first != int(PpTok.STRING_LITERAL) || byte_at(ev, ev.pos, 0) != '"') {
            return skip_query(ev, here(ev), "expected string literal in '__has_warning'")
        }
        name = slice_bytes(ev, ev.toks[ev.pos].at + 1, ev.toks[ev.pos].len - 2)
        ev.pos++
    } elif (first == int(PpTok.RPAREN)) {
        return skip_query(ev, here(ev), "too few arguments provided to function-like macro invocation")
    } elif (first == int(PpTok.LPAREN)) {
        return skip_query(ev, here(ev), "nested parentheses not permitted in '{q}'")
    } elif (first != int(PpTok.IDENTIFIER)) {
        return skip_query(ev, here(ev), "builtin feature check macro requires a parenthesized identifier")
    } else {
        name = spelling(ev, ev.pos)
        ev.pos++
        if (q == "__has_c_attribute" && peek_kind(ev) == int(PpTok.COLONCOLON) && ev.pos + 1 < length(ev.toks)
                && ev.toks[ev.pos + 1].kind == int(PpTok.IDENTIFIER)) {
            name = "{scope_name(name)}::{normalized(spelling(ev, ev.pos + 1))}"
            ev.pos += 2
        } elif (q == "__has_feature" || q == "__has_extension" || q == "__has_attribute" || q == "__has_c_attribute"
                || q == "__has_declspec_attribute") {
            name = normalized(name)
        } elif (starts_with(q, "__is_target_")) {
            name = to_lower(name)
        }
    }
    if (q == "__has_warning" && !starts_with(name, "-W")) {
        warn(ev, ev.pos - 1, "__has_warning expected option name (e.g. \"-Wundef\")")
    }
    let fallback = q == "__is_identifier" ? 1l : 0l
    v = signed_value(q == "__building_module" ? 0l : (ev.features.answers?["{q} {name}"] ?? fallback))
    if (peek_kind(ev) != int(PpTok.RPAREN)) {
        if (at_end(ev)) {
            return fail_at_end(ev, "unterminated function-like macro invocation")
        }
        let comma = peek_kind(ev) == int(PpTok.COMMA)
        return skip_query(ev, here(ev), comma ? "too many arguments provided to function-like macro invocation"
                                                       : "missing ')' after '{spelling(ev, ev.pos - 1)}'")
    }
    ev.pos++
    return true
}

// `defined X` or `defined ( X )`
def private defined_value(var ev : PpEval; var v : PpValue; ask : block<(what : PpEvalAsk; sym, first, last : int) : int>) : bool {
    let name = ev.pos - 1
    let paren = peek_kind(ev) == int(PpTok.LPAREN)
    if (paren) {
        ev.pos++
    }
    if (at_end(ev)) {
        return fail(ev, -1, "macro name missing")
    }
    if (peek_kind(ev) != int(PpTok.IDENTIFIER)) {
        return fail(ev, ev.pos, "macro name must be an identifier")
    }
    v = signed_value(int64(invoke(ask, PpEvalAsk.defined, ev.toks[ev.pos].sym, ev.pos, ev.pos)))
    ev.pos++
    if (paren) {
        if (peek_kind(ev) != int(PpTok.RPAREN)) {
            return fail(ev, here(ev), "missing ')' after 'defined'")
        }
        ev.pos++
    }
    if (ev.toks[name].expanded_defined) {
        warn(ev, name, "macro expansion producing 'defined' has undefined behavior")
    }
    return true
}

// The expression

// clang's precedence of a binary operator token, 0 for a token that ends an operand list (the
// line's end, `)`), -1 for a token that is no binary operator; `:` is 1, below the comma, so only
// an operand list inside parentheses reads it, as "':' without preceding '?'"
def private precedence(kind : int) : int {
    if (kind == int(PpTok.EOF) || kind == int(PpTok.RPAREN)) {
        return 0
    } elif (kind == int(PpTok.COLON)) {
        return 1
    } elif (kind == int(PpTok.COMMA)) {
        return 2
    } elif (kind == int(PpTok.QUESTION)) {
        return 3
    } elif (kind == int(PpTok.OR_OR)) {
        return 4
    } elif (kind == int(PpTok.AND_AND)) {
        return 5
    } elif (kind == int(PpTok.PIPE)) {
        return 6
    } elif (kind == int(PpTok.CARET)) {
        return 7
    } elif (kind == int(PpTok.AMP)) {
        return 8
    } elif (kind == int(PpTok.EQ) || kind == int(PpTok.NE)) {
        return 9
    } elif (kind == int(PpTok.LESS) || kind == int(PpTok.GREATER) || kind == int(PpTok.LE) || kind == int(PpTok.GE)) {
        return 10
    } elif (kind == int(PpTok.SHL) || kind == int(PpTok.SHR)) {
        return 11
    } elif (kind == int(PpTok.PLUS) || kind == int(PpTok.MINUS)) {
        return 12
    } elif (kind == int(PpTok.STAR) || kind == int(PpTok.SLASH) || kind == int(PpTok.PERCENT)) {
        return 13
    }
    return -1
}

// one operand: a constant, a name, `defined`, a query, a unary operator and its operand, or a
// parenthesized expression
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-grammar")]
def private eval_value(var ev : PpEval; var v : PpValue; live : bool; ask : block<(what : PpEvalAsk; sym, first, last : int) : int>) : bool {
    if (at_end(ev)) {
        return fail(ev, -1, "expected value in expression")
    }
    let i = ev.pos
    let kind = ev.toks[i].kind
    ev.pos++
    if (kind == int(PpTok.IDENTIFIER)) {
        if (spelled_is(ev, i, "defined")) {
            return defined_value(ev, v, ask)
        }
        var q = query_of(ev, i)
        if (!empty(q) && invoke(ask, PpEvalAsk.builtin, ev.toks[i].sym, i, i) == 0) {
            q = ""
        }
        if (q == "__has_include" || q == "__has_include_next" || q == "__has_embed") {
            return include_query(ev, q, i, v, live, ask)
        } elif (!empty(q)) {
            return feature_query(ev, q, v)
        }
        v = signed_value(0l)
        if (peek_kind(ev) == int(PpTok.LPAREN)) {
            return fail(ev, i, "function-like macro '{spelling(ev, i)}' is not defined")
        }
        return true
    } elif (kind == int(PpTok.PP_NUMBER)) {
        return number_value(ev, i, v, live)
    } elif (kind == int(PpTok.CHAR_CONSTANT)) {
        return char_value(ev, i, v)
    } elif (kind == int(PpTok.LPAREN)) {
        return false if (!eval_value(ev, v, live, ask) || !sub_expr(ev, v, 1, live, ask))
        if (peek_kind(ev) != int(PpTok.RPAREN)) {
            return fail(ev, here(ev), "expected ')' in preprocessor expression")
        }
        ev.pos++
        return true
    } elif (kind == int(PpTok.PLUS) || kind == int(PpTok.MINUS) || kind == int(PpTok.TILDE) || kind == int(PpTok.EXCLAIM)) {
        return false if (!eval_value(ev, v, live, ask))
        if (kind == int(PpTok.MINUS)) {
            if (live && !v.unsigned && v.bits == SIGN_BIT) {
                warn(ev, i, "integer overflow in preprocessor expression")
            }
            v.bits = ~v.bits + 1ul
        } elif (kind == int(PpTok.TILDE)) {
            v.bits = ~v.bits
        } elif (kind == int(PpTok.EXCLAIM)) {
            v = signed_value(v.bits == 0ul ? 1l : 0l)
        }
        return true
    }
    return fail(ev, i, operand_error(kind))
}

// the error of token kind `kind` where an operand stands: a `)` is a missing value, as in clang
def private operand_error(kind : int) : string =>
    kind == int(PpTok.RPAREN) ? "expected value in expression" : "invalid token at start of a preprocessor expression"

// the operators of precedence `min_prec` and above after the operand `lhs`, as clang's
// EvaluateDirectiveSubExpr folds them; `live` is false inside an operand short-circuiting skips
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-grammar")]
def private sub_expr(var ev : PpEval; var lhs : PpValue; min_prec : int; live : bool;
                     ask : block<(what : PpEvalAsk; sym, first, last : int) : int>) : bool {
    var peek = precedence(peek_kind(ev))
    while (true) {
        if (peek < 0) {
            return fail(ev, here(ev), "token is not a valid binary operator in a preprocessor subexpression")
        }
        return true if (peek < min_prec)
        let this_prec = peek
        let op_at = ev.pos
        let op = ev.toks[op_at].kind
        if (op == int(PpTok.COLON)) {
            return fail(ev, op_at, "':' without preceding '?'")
        }
        ev.pos++
        var rhs_live = live
        if ((op == int(PpTok.AND_AND) && lhs.bits == 0ul) || (op == int(PpTok.OR_OR) && lhs.bits != 0ul)
                || (op == int(PpTok.QUESTION) && lhs.bits == 0ul)) {
            rhs_live = false
        }
        var rhs : PpValue
        return false if (!eval_value(ev, rhs, rhs_live, ask))
        let rhs_prec = op == int(PpTok.QUESTION) ? 2 : this_prec + 1
        peek = precedence(peek_kind(ev))
        if (peek >= rhs_prec) {
            return false if (!sub_expr(ev, rhs, rhs_prec, rhs_live, ask))
            peek = precedence(peek_kind(ev))
        }
        if (op == int(PpTok.QUESTION)) {
            if (peek_kind(ev) != int(PpTok.COLON)) {
                return fail(ev, here(ev), "expected ':'")
            }
            ev.pos++
            let after_live = live && lhs.bits == 0ul
            var after : PpValue
            return false if (!eval_value(ev, after, after_live, ask) || !sub_expr(ev, after, this_prec, after_live, ask))
            let unsigned = rhs.unsigned || after.unsigned
            lhs = PpValue(bits = lhs.bits != 0ul ? rhs.bits : after.bits, unsigned = unsigned)
            peek = precedence(peek_kind(ev))
            continue
        }
        return false if (!binary(ev, op, op_at, lhs, rhs, live))
    }
    return true
}

// lhs `op` rhs folded into `lhs` in intmax_t, or uintmax_t when either operand is unsigned (C11
// 6.10.1p4, the usual arithmetic conversions); a comparison or a logical operator gives a signed 0 or 1
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-arith")]
def private binary(var ev : PpEval; op, op_at : int; var lhs : PpValue; rhs : PpValue; live : bool) : bool {  // nolint:STYLE037 - one arm per operator
    if (op == int(PpTok.AND_AND) || op == int(PpTok.OR_OR)) {
        let both = op == int(PpTok.AND_AND) ? lhs.bits != 0ul && rhs.bits != 0ul : lhs.bits != 0ul || rhs.bits != 0ul
        lhs = signed_value(both ? 1l : 0l)
        return true
    } elif (op == int(PpTok.COMMA)) {
        lhs = rhs
        return true
    } elif (op == int(PpTok.SHL) || op == int(PpTok.SHR)) {
        shift(ev, op, op_at, lhs, rhs, live)
        return true
    }
    let unsigned = lhs.unsigned || rhs.unsigned
    if (unsigned && live) {
        if (is_negative(lhs)) {
            warn(ev, op_at, "left side of operator converted from negative value to unsigned: {value_text(lhs)} to {decimal(lhs.bits)}")
        }
        if (is_negative(rhs)) {
            warn(ev, op_at, "right side of operator converted from negative value to unsigned: {value_text(rhs)} to {decimal(rhs.bits)}")
        }
    }
    let a = lhs.bits
    let b = rhs.bits
    var overflow = false
    var r = 0ul
    if (op == int(PpTok.PLUS)) {
        r = a + b
        overflow = !unsigned && ((a ^ r) & (b ^ r) & SIGN_BIT) != 0ul
    } elif (op == int(PpTok.MINUS)) {
        r = a - b
        overflow = !unsigned && ((a ^ b) & (a ^ r) & SIGN_BIT) != 0ul
    } elif (op == int(PpTok.STAR)) {
        r = a * b
        if (!unsigned && a != 0ul && b != 0ul) {
            let sa = int64(a)
            let sb = int64(b)
            overflow = (sa == -1l && b == SIGN_BIT) || (sb == -1l && a == SIGN_BIT) || (sb != -1l && int64(r) / sb != sa)
        }
    } elif (op == int(PpTok.SLASH) || op == int(PpTok.PERCENT)) {
        if (b == 0ul) {
            if (!live) {
                lhs = PpValue(bits = 0ul, unsigned = unsigned)
                return true
            }
            return fail(ev, op_at, op == int(PpTok.SLASH) ? "division by zero in preprocessor expression" : "remainder by zero in preprocessor expression")
        }
        if (unsigned) {
            r = op == int(PpTok.SLASH) ? a / b : a % b
        } elif (int64(b) == -1l) {
            overflow = op == int(PpTok.SLASH) && a == SIGN_BIT
            r = op == int(PpTok.SLASH) ? ~a + 1ul : 0ul
        } else {
            r = uint64(op == int(PpTok.SLASH) ? int64(a) / int64(b) : int64(a) % int64(b))
        }
    } elif (op == int(PpTok.AMP)) {
        r = a & b
    } elif (op == int(PpTok.CARET)) {
        r = a ^ b
    } elif (op == int(PpTok.PIPE)) {
        r = a | b
    } else {
        lhs = signed_value(compare(op, a, b, unsigned) ? 1l : 0l)
        return true
    }
    if (overflow && live) {
        warn(ev, op_at, "integer overflow in preprocessor expression")
    }
    lhs = PpValue(bits = r, unsigned = unsigned)
    return true
}

def private compare(op : int; a, b : uint64; unsigned : bool) : bool {
    if (op == int(PpTok.EQ)) {
        return a == b
    } elif (op == int(PpTok.NE)) {
        return a != b
    }
    let less = unsigned ? a < b : int64(a) < int64(b)
    let greater = unsigned ? a > b : int64(a) > int64(b)
    if (op == int(PpTok.LESS)) {
        return less
    } elif (op == int(PpTok.GREATER)) {
        return greater
    } elif (op == int(PpTok.LE)) {
        return !greater
    }
    return !less
}

// `<<` and `>>`: no usual conversion, the result has the left operand's type; a count past the
// width is clang's overflow (`<<` gives 0, `>>` shifts by 63); `<<` that drops a set bit, or the
// sign of a signed value, overflows too
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-arith")]
def private shift(var ev : PpEval; op, op_at : int; var lhs : PpValue; rhs : PpValue; live : bool) {
    let a = lhs.bits
    var overflow = false
    if (op == int(PpTok.SHL)) {
        if (rhs.bits >= 64ul) {
            overflow = true
            lhs.bits = 0ul
        } else {
            let r = a << rhs.bits
            if (lhs.unsigned) {
                overflow = (r >> rhs.bits) != a
            } else {
                overflow = int64(r) >> int64(rhs.bits) != int64(a)
            }
            lhs.bits = r
        }
    } else {
        var count = uint64(uint(rhs.bits & 0xFFFFFFFFul))
        if (count >= 64ul) {
            overflow = true
            count = 63ul
        }
        lhs.bits = lhs.unsigned ? a >> count : uint64(int64(a) >> int64(count))
    }
    if (overflow && live) {
        warn(ev, op_at, "integer overflow in preprocessor expression")
    }
}

//! The feature query in `ev.toks` - its name, `(`, its operand and `)`, no include query -
//! answered as an `#if` line answers it, for a query in the text of a unit, which clang replaces
//! with its answer; `ev.diags` holds its diagnostics, and an error that fails a condition answers 0.
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-queries")]
def pp_eval_query(var ev : PpEval) : int64 {
    ev.diags |> clear()
    ev.pos = 1
    ev.in_text = true
    var v : PpValue
    return feature_query(ev, query_of(ev, 0), v) ? int64(v.bits) : 0l
}

//! The `#if` or `#elif` expression in `ev.toks` evaluated (C11 6.10.1), every constant an intmax_t
//! or uintmax_t, as clang 22 evaluates it; `ev.diags` holds its diagnostics. `ask` answers
//! `defined` (by symbol) and the include queries (by the line's tokens `first` to `last` that
//! name the file). An error fails the condition, so its group is skipped, except tokens after a
//! complete expression, which clang reports and then takes the value of.
[arch(at="ARCHITECTURE_EVAL.md#pp-eval")]
def pp_eval_condition(var ev : PpEval; ask : block<(what : PpEvalAsk; sym, first, last : int) : int>) : PpEvalResult {
    ev.diags |> clear()
    ev.pos = 0
    ev.in_text = false
    var v : PpValue
    if (!eval_value(ev, v, true, ask) || !sub_expr(ev, v, 3, true, ask)) {
        return PpEvalResult(value = false, failed = true)
    }
    if (!at_end(ev)) {
        ev.diags |> push(PpEvalDiag(error = true, token = ev.pos, what = "expected end of line in preprocessor expression"))
    }
    return PpEvalResult(value = v.bits != 0ul, failed = false)
}
