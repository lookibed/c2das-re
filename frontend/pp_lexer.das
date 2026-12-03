options gen2
options indenting = 4

module pp_lexer public

require strings
require daslib/fio
require flex/flex_macro public
require pp_ucn_names
require math

//! The kind of a preprocessing token (C11 6.4). A one-byte punctuator's kind is its byte; a digraph
//! has the kind of the punctuator it spells (`<:` is LBRACKET).
enum PpTok {
    EOF = 0
    IDENTIFIER = 256
    PP_NUMBER = 257
    CHAR_CONSTANT = 258
    STRING_LITERAL = 259
    HEADER_NAME = 260
    OTHER = 261
    ELLIPSIS = 262
    ARROW = 263
    INC = 264
    DEC = 265
    SHL = 266
    SHR = 267
    LE = 268
    GE = 269
    EQ = 270
    NE = 271
    AND_AND = 272
    OR_OR = 273
    MUL_ASSIGN = 274
    DIV_ASSIGN = 275
    MOD_ASSIGN = 276
    ADD_ASSIGN = 277
    SUB_ASSIGN = 278
    SHL_ASSIGN = 279
    SHR_ASSIGN = 280
    AND_ASSIGN = 281
    XOR_ASSIGN = 282
    OR_ASSIGN = 283
    HASHHASH = 284
    INVALID_BYTE = 285      //!< the scanner's kind of a byte that starts no UTF-8 character; `pp_next` hands it out as OTHER
    COLONCOLON = 286
    UCN_IDENTIFIER = 287    //!< the scanner's kind of an identifier spelled with a UCN; `pp_next` hands it out as IDENTIFIER, interned by its name
    BAD_UCN = 288           //!< the scanner's kind of a UCN clang refuses (`UcnFault`); `pp_next` hands it out as OTHER, with clang's error
    BAD_RAW_STRING = 289    //!< the scanner's kind of a raw string clang refuses; `pp_next` hands it out as OTHER, with clang's error
    EXCLAIM = 33
    HASH = 35
    PERCENT = 37
    AMP = 38
    LPAREN = 40
    RPAREN = 41
    STAR = 42
    PLUS = 43
    COMMA = 44
    MINUS = 45
    PERIOD = 46
    SLASH = 47
    COLON = 58
    SEMI = 59
    LESS = 60
    ASSIGN = 61
    GREATER = 62
    QUESTION = 63
    LBRACKET = 91
    RBRACKET = 93
    CARET = 94
    LBRACE = 123
    PIPE = 124
    RBRACE = 125
    TILDE = 126
}

//! One preprocessing token, placed in its original file: `offset` and `len` are bytes of the file as
//! read, a line splice inside the token counted in `len`.
struct PpToken {
    kind : int
    file : int
    offset : int
    len : int
    line : int
    col : int
    sym : int           //!< the interned name of an IDENTIFIER; -1 for every other kind
    has_space : bool    //!< whitespace or a comment lies between the previous token and this one
    at_bol : bool       //!< the first token of its line, a comment counting as one space (C11 6.10p2)
}

//! A line splice removed in translation phase 2: its backslash is at `from` in the file, and the
//! working buffer's bytes from `at` on start at `orig`, the first byte after the removed newline.
struct PpSplice {
    at : int
    from : int
    orig : int
}

//! A malformed span the lexer met and took as tokens all the same, placed in the original file.
struct PpDiag {
    file : int
    offset : int
    line : int
    col : int
    what : string
    skipped : bool      //!< met in a group the directive layer skips, which clang scans for directives alone and does not diagnose
    directive : bool    //!< the bad byte of a token on a directive's line, which clang does not diagnose
    on_lines : bool     //!< diagnosed on a directive's line too, as clang diagnoses a UCN it refuses
    when_skipped : bool //!< diagnosed in a skipped group too, as clang diagnoses a UCN naming a basic character or a surrogate
    undecided : bool    //!< met in a group an undecided conditional chose, which may not be clang's
    compile : bool      //!< clang's compile raises it and its `-E` does not: `-E` passes the byte through
    literal : bool      //!< the bad byte of a prefixed literal, clang's compile error once its parser reads the token
    warning : bool      //!< clang's warning, not its error: a literal no quote closes, an empty character constant, a UCN that fails
    pname : int         //!< the presumed file name `#line` gives the place, an index of the directive layer's `names`
    pline : uint        //!< the presumed line; both the directive layer's to set, 0 under the lexer alone
}

//! A place in a file: its id, byte offset, line and column, as a token's.
struct PpPlace {
    file : int
    offset : int
    line : int
    col : int
}

//! The lexer over one file at a time: `pp_open` hands it the file's bytes, `pp_next` reads one token
//! into `tok`. Its interner `flex.syms` outlives a reopen, so a name has one symbol across files.
struct PpLexer {
    flex : FlexLexer
    tok : PpToken
    file : int
    splices : array<PpSplice>   //!< empty when the file holds no line splice: the scanner reads the file's own bytes
    lone_crs : array<int>       //!< the working-buffer offsets of the newlines a lone `\r` became
    removed : array<uint8>      //!< the bytes of every splice in the table, in its order: splice `s`'s at `s.from - s.at + restored`
    restored : int              //!< the removed bytes a raw string put back into the working buffer so far
    applied : int               //!< the splices that lie before `tok`
    diags : array<PpDiag>
    name : array<uint8>         //!< the UTF-8 name of an identifier spelled with a UCN, reused
}

let private HEADER_COND = 1

// the value of hex digit `c`, -1 for any other byte
def private hex_value(c : int) : int {
    return c - '0' if (is_number(c))
    return c - 'a' + 10 if (c >= 'a' && c <= 'f')
    return c - 'A' + 10 if (c >= 'A' && c <= 'F')
    return -1
}

//! Code point `cp` appended to `dst` in UTF-8.
def pp_put_utf8(var dst : array<uint8>; cp : uint) {
    if (cp < 0x80u) {
        dst |> push(uint8(cp))
    } elif (cp < 0x800u) {
        dst |> push(uint8(0xC0u | (cp >> 6u)))
        dst |> push(uint8(0x80u | (cp & 0x3Fu)))
    } elif (cp < 0x10000u) {
        dst |> push(uint8(0xE0u | (cp >> 12u)))
        dst |> push(uint8(0x80u | ((cp >> 6u) & 0x3Fu)))
        dst |> push(uint8(0x80u | (cp & 0x3Fu)))
    } else {
        dst |> push(uint8(0xF0u | ((cp >> 18u) & 0x07u)))
        dst |> push(uint8(0x80u | ((cp >> 12u) & 0x3Fu)))
        dst |> push(uint8(0x80u | ((cp >> 6u) & 0x3Fu)))
        dst |> push(uint8(0x80u | (cp & 0x3Fu)))
    }
}

//! The code points C11 Annex D admits in an identifier (D.1 and D.2), the ranges of the identifier
//! rule's continuing class, in order; D.2's (`ANNEX_D2`), combining marks, start none.
let private ANNEX_D <- [
    uint2(0xA8u, 0xA8u), uint2(0xAAu, 0xAAu), uint2(0xADu, 0xADu), uint2(0xAFu, 0xAFu), uint2(0xB2u, 0xB5u),
    uint2(0xB7u, 0xBAu), uint2(0xBCu, 0xBEu), uint2(0xC0u, 0xD6u), uint2(0xD8u, 0xF6u), uint2(0xF8u, 0xFFu),
    uint2(0x100u, 0x167Fu), uint2(0x1681u, 0x180Du), uint2(0x180Fu, 0x1FFFu), uint2(0x200Bu, 0x200Du),
    uint2(0x202Au, 0x202Eu), uint2(0x203Fu, 0x2040u), uint2(0x2054u, 0x2054u), uint2(0x2060u, 0x206Fu),
    uint2(0x2070u, 0x218Fu), uint2(0x2460u, 0x24FFu), uint2(0x2776u, 0x2793u), uint2(0x2C00u, 0x2DFFu),
    uint2(0x2E80u, 0x2FFFu), uint2(0x3004u, 0x3007u), uint2(0x3021u, 0x302Fu), uint2(0x3031u, 0x303Fu),
    uint2(0x3040u, 0xD7FFu), uint2(0xF900u, 0xFD3Du), uint2(0xFD40u, 0xFDCFu), uint2(0xFDF0u, 0xFE44u),
    uint2(0xFE47u, 0xFFFDu), uint2(0x10000u, 0x1FFFDu), uint2(0x20000u, 0x2FFFDu), uint2(0x30000u, 0x3FFFDu),
    uint2(0x40000u, 0x4FFFDu), uint2(0x50000u, 0x5FFFDu), uint2(0x60000u, 0x6FFFDu), uint2(0x70000u, 0x7FFFDu),
    uint2(0x80000u, 0x8FFFDu), uint2(0x90000u, 0x9FFFDu), uint2(0xA0000u, 0xAFFFDu), uint2(0xB0000u, 0xBFFFDu),
    uint2(0xC0000u, 0xCFFFDu), uint2(0xD0000u, 0xDFFFDu), uint2(0xE0000u, 0xEFFFDu)
]

let private ANNEX_D2 <- [uint2(0x300u, 0x36Fu), uint2(0x1DC0u, 0x1DFFu), uint2(0x20D0u, 0x20FFu), uint2(0xFE20u, 0xFE2Fu)]

//! The code points clang's lexer warns of in a name past its first character (its homoglyph table):
//! with 0 the invisible ones, else the ASCII symbol each looks like; ordered.
let private ID_LOOKALIKES <- [
    uint2(0xADu, 0u), uint2(0x1C3u, 33u), uint2(0x37Eu, 59u), uint2(0x200Bu, 0u), uint2(0x200Cu, 0u),
    uint2(0x200Du, 0u), uint2(0x2060u, 0u), uint2(0x2061u, 0u), uint2(0x2062u, 0u), uint2(0x2063u, 0u),
    uint2(0x2064u, 0u), uint2(0xA789u, 58u), uint2(0xFEFFu, 0u), uint2(0xFF01u, 33u), uint2(0xFF03u, 35u),
    uint2(0xFF04u, 36u), uint2(0xFF05u, 37u), uint2(0xFF06u, 38u), uint2(0xFF08u, 40u), uint2(0xFF09u, 41u),
    uint2(0xFF0Au, 42u), uint2(0xFF0Bu, 43u), uint2(0xFF0Cu, 44u), uint2(0xFF0Du, 45u), uint2(0xFF0Eu, 46u),
    uint2(0xFF0Fu, 47u), uint2(0xFF1Au, 58u), uint2(0xFF1Bu, 59u), uint2(0xFF1Cu, 60u), uint2(0xFF1Du, 61u),
    uint2(0xFF1Eu, 62u), uint2(0xFF1Fu, 63u), uint2(0xFF20u, 64u), uint2(0xFF3Bu, 91u), uint2(0xFF3Cu, 92u),
    uint2(0xFF3Du, 93u), uint2(0xFF3Eu, 94u), uint2(0xFF5Bu, 123u), uint2(0xFF5Cu, 124u),
    uint2(0xFF5Du, 125u), uint2(0xFF5Eu, 126u)
]

// whether code point `cp` lies in one of the ordered ranges `ranges`
def private in_ranges(ranges : array<uint2>; cp : uint) : bool {
    for (r in ranges) {
        return true if (cp >= r.x && cp <= r.y)
        return false if (cp < r.x)
    }
    return false
}

//! Why clang refuses a UCN wherever it stands (C11 6.4.3p2): digits past 32 bits, a control
//! character, another character below U+00A0 (`$`, `@` and a backquote among them, which Annex D.1
//! does not admit), a surrogate.
enum private UcnFault {
    none
    overflow
    control
    basic
    surrogate
    unknown_name    //!< a named one whose name clang's table does not hold
    incomplete      //!< `\N\{\}`, an empty name: no UCN, its backslash a token alone
}

//! A UCN read at a backslash: the code point it names, the index past it, whether its digits run past
//! 32 bits; a named one (`\N\{...\}`) the code point of its name, or why it names none.
struct private Ucn {
    cp : uint
    stop : int
    overflow : bool
    named : bool
    unknown : bool
    incomplete : bool
}

// whether the bytes `p[at .. stop)` start with `s`
def private starts_with_text(p : uint8 const?; at, stop : int; s : string) : bool {
    var k = 0
    peek_data(s) $(bytes) {
        while (k < length(bytes) && at + k < stop && unsafe(p[at + k]) == bytes[k]) {
            k++
        }
        k = k == length(bytes) ? k : -1
    }
    return k >= 0
}

//! The short names of the Hangul jamo (Unicode 3.12): the leading consonants, the vowels, the
//! trailing consonants of a syllable's name, each in its index order.
let private HANGUL_L <- ["G", "GG", "N", "D", "DD", "R", "M", "B", "BB", "S", "SS", "", "J", "JJ", "C", "K", "T", "P", "H"]
let private HANGUL_V <- ["A", "AE", "YA", "YAE", "EO", "E", "YEO", "YE", "O", "WA", "WAE", "OE", "YO", "U", "WEO", "WE", "WI", "YU", "EU", "YI", "I"]
let private HANGUL_T <- ["", "G", "GG", "GS", "N", "NJ", "NH", "D", "L", "LG", "LM", "LB", "LS", "LT", "LP", "LH", "M", "B", "BS", "S", "SS",
                         "NG", "J", "C", "K", "T", "P", "H"]

// the index of the longest of `jamo` the bytes `p[at .. stop)` start with, -1 when none does
def private longest_jamo(p : uint8 const?; at, stop : int; jamo : array<string>) : int {
    var best = -1
    for (k in range(length(jamo))) {
        if ((best < 0 || length(jamo[k]) > length(jamo[best])) && starts_with_text(p, at, stop, jamo[k])) {
            best = k
        }
    }
    return best
}

// the Hangul syllable the name `p[from .. stop)` spells, `HANGUL SYLLABLE ` and the longest leading
// consonant, vowel and trailing consonant in turn, nothing after them; -1 for another name
[arch(at="ARCHITECTURE_UCN.md#pp-ucn-names")]
def private hangul_syllable(p : uint8 const?; from, stop : int) : int {
    let prefix = "HANGUL SYLLABLE "
    return -1 if (!starts_with_text(p, from, stop, prefix))
    var at = from + length(prefix)
    let l = longest_jamo(p, at, stop, HANGUL_L)
    at += length(HANGUL_L[l])
    let v = longest_jamo(p, at, stop, HANGUL_V)
    at += v >= 0 ? length(HANGUL_V[v]) : 0
    let t = longest_jamo(p, at, stop, HANGUL_T)
    at += length(HANGUL_T[t])
    return -1 if (v < 0 || at != stop)
    return 0xAC00 + (l * length(HANGUL_V) + v) * length(HANGUL_T) + t
}

// the code point a derived name `p[from .. stop)` spells: a prefix of `UCN_DERIVED_PREFIXES`, then
// upper-case hex digits to the end - leading zeros too, at most 64 bits - in that prefix's range; -1
// for another name
[arch(at="ARCHITECTURE_UCN.md#pp-ucn-names")]
def private derived_name(p : uint8 const?; from, stop : int) : int {
    for (k in range(length(UCN_DERIVED_PREFIXES))) {
        continue if (!starts_with_text(p, from, stop, UCN_DERIVED_PREFIXES[k]))
        var at = from + length(UCN_DERIVED_PREFIXES[k])
        var v = 0ul
        var digits = true
        while (digits && at < stop) {
            let c = int(unsafe(p[at]))
            let d = is_number(c) ? c - '0' : (c >= 'A' && c <= 'F') ? c - 'A' + 10 : -1
            digits = d >= 0 && (v >> 60ul) == 0ul
            v = (v << 4ul) | uint64(max(d, 0))
            at++
        }
        let r = UCN_DERIVED_RANGES[k]
        return int(v) if (digits && v >= uint64(r.x) && v <= uint64(r.y))
    }
    return -1
}

// the name `p[from .. stop)` against the zero-ended entry at `q`, which ends at its `:`: below 0,
// 0 or above 0 as the name sorts before, equal to or after it by bytes
def private compare_head(p : uint8 const?; from, stop : int; q : uint8 const?) : int {
    var k = 0
    while (true) {
        let a = from + k < stop ? int(unsafe(p[from + k])) : -1
        let b = int(unsafe(q[k])) == ':' ? -1 : int(unsafe(q[k]))
        return a - b if (a != b || a < 0)
        k++
    }
    return 0
}

// the code point of the explicit name `p[from .. stop)` in the block at `q` (`UCN_NAME_BLOCKS`):
// each entry is the name before it cut to its prefix byte's length with the rest appended, read
// against the name without building it, `m` the bytes the entry shares with the name; -1 when the
// block does not hold it
[arch(at="ARCHITECTURE_UCN.md#pp-ucn-table")]
def private block_code_point(p : uint8 const?; from, stop : int; q : uint8 const?) : int {
    let n = stop - from
    var i = 0
    var m = 0
    while (int(unsafe(q[i])) != 0) {
        let kept = int(unsafe(q[i])) - UCN_PREFIX_BASE
        i++
        var len = kept
        m = min(kept, m)
        while (int(unsafe(q[i])) != ':') {
            if (m == len && m < n && unsafe(p[from + m]) == unsafe(q[i])) {
                m++
            }
            len++
            i++
        }
        i++
        var cp = 0
        while (int(unsafe(q[i])) != ',' && int(unsafe(q[i])) != 0) {
            let c = int(unsafe(q[i]))
            cp = cp * 16 + (is_number(c) ? c - '0' : c - 'A' + 10)
            i++
        }
        return cp if (m == n && len == n)
        i += int(unsafe(q[i])) == ',' ? 1 : 0
    }
    return -1
}

//! The code point the name `p[from .. stop)` of a `\N\{...\}` names, as clang 22 reads one: an
//! explicit name or alias of the generated table (`pp_ucn_names.das`), a Hangul syllable, a derived
//! ideograph name; matched by its exact bytes. -1 for a name clang does not know.
[arch(at="ARCHITECTURE_UCN.md#pp-ucn-names")]
def pp_ucn_name(p : uint8 const?; from, stop : int) : int {
    let hangul = hangul_syllable(p, from, stop)
    return hangul if (hangul >= 0)
    let derived = derived_name(p, from, stop)
    return derived if (derived >= 0)
    var lo = 0
    var hi = length(UCN_NAME_BLOCKS) - 1
    while (lo < hi) {
        let mid = (lo + hi + 1) / 2
        let head = unsafe(reinterpret<uint8 const?>(UCN_NAME_BLOCKS[mid]))
        if (compare_head(p, from, stop, unsafe(head + 1)) < 0) {
            hi = mid - 1
        } else {
            lo = mid
        }
    }
    return block_code_point(p, from, stop, unsafe(reinterpret<uint8 const?>(UCN_NAME_BLOCKS[lo])))
}

//! the UCN at `p[i]`, a backslash, of the `len` bytes at `p`: `\uXXXX`, `\UXXXXXXXX`, the delimited
//! `\u{...}` and the named `\N{...}` clang reads, a name to its first `}`, which every token the
//! identifier and pp-number rules take holds
[arch(at="ARCHITECTURE.md#pp-tokens")]
def private read_ucn(p : uint8 const?; i, len : int) : Ucn {
    let kind = i + 1 < len ? int(unsafe(p[i + 1])) : 0
    let delimited = (kind == 'u' || kind == 'N') && i + 2 < len && int(unsafe(p[i + 2])) == '{'
    var u = Ucn(stop = delimited ? i + 3 : i + 2, named = kind == 'N')
    if (u.named) {
        while (delimited && u.stop < len && int(unsafe(p[u.stop])) != '}') {
            u.stop++
        }
        u.incomplete = u.stop == i + 3
        let cp = u.incomplete ? -1 : pp_ucn_name(p, i + 3, u.stop)
        u.unknown = !u.incomplete && cp < 0
        u.cp = uint(max(cp, 0))
        u.stop++
        return u
    }
    let digits = kind == 'u' ? 4 : 8
    let stop = delimited || u.stop + digits > len ? len : u.stop + digits
    while (u.stop < stop && hex_value(int(unsafe(p[u.stop]))) >= 0) {
        if (u.cp > 0x0FFFFFFFu) {
            u.overflow = true
        } else {
            u.cp = (u.cp << 4u) | uint(hex_value(int(unsafe(p[u.stop]))))
        }
        u.stop++
    }
    if (delimited && u.stop < len && int(unsafe(p[u.stop])) == '}') {
        u.stop++
    }
    return u
}

// why clang refuses UCN `u`, as its lexer reads one
def private ucn_fault(u : Ucn) : UcnFault {
    return UcnFault.incomplete if (u.incomplete)
    return UcnFault.unknown_name if (u.unknown)
    return UcnFault.overflow if (u.overflow)
    return UcnFault.control if (u.cp < 0x20u || (u.cp >= 0x7Fu && u.cp < 0xA0u))
    return UcnFault.basic if (u.cp < 0xA0u)
    return UcnFault.surrogate if (u.cp >= 0xD800u && u.cp <= 0xDFFFu)
    return UcnFault.none
}

// whether code point `cp` is Unicode whitespace, which ends clang's identifier
def private unicode_space(cp : uint) : bool {
    return (cp == 0xA0u || cp == 0x1680u || cp == 0x180Eu || (cp >= 0x2000u && cp <= 0x200Au) || cp == 0x2028u || cp == 0x2029u
            || cp == 0x202Fu || cp == 0x205Fu || cp == 0x3000u)
}

//! Whether code point `cp` is whitespace to clang's compile: Unicode whitespace and U+0085, which a
//! name does not take either.
def pp_unicode_space(cp : uint) : bool => cp == 0x85u || unicode_space(cp)

//! Whether the OTHER token spelled by the `len` bytes at `p` is one character clang's compile reads
//! as whitespace (`pp_unicode_space`), in UTF-8 or as a UCN.
def pp_unicode_space_token(p : uint8 const?; len : int) : bool {
    if (int(unsafe(p[0])) == '\\') {
        let u = read_ucn(p, 0, len)
        return u.stop == len && ucn_fault(u) == UcnFault.none && pp_unicode_space(u.cp)
    }
    let c = utf8_char(p, 0, len)
    return c.y == len && pp_unicode_space(uint(c.x))
}

// the scanned token cut back to its first `n` bytes, the scanner resuming after them
def private cut_token(var lx : FlexLexer; n : int) {
    lx.pos = lx.tok.start + n
    lx.col = lx.tok.col + n
    lx.tok.len = n
}

//! the identifier rule's token, as clang lexes it: a UCN clang refuses (`UcnFault`) ends the name
//! before it, and first is BAD_UCN, a token of its own - its backslash alone for digits past 32 bits,
//! the scanner reading on at the `u`; so does Unicode whitespace, which first is OTHER, as a first UCN
//! Annex D.1 does not admit is - each cut back to the UCN. A `\N` that is no UCN ends the name before
//! its backslash, which first is OTHER alone. Else UCN_IDENTIFIER when a UCN is in it - any other
//! past the first character, one past U+10FFFF too, as clang takes one there - and IDENTIFIER,
//! interned, when none is.
[arch(at="ARCHITECTURE.md#pp-tokens")]
def private identifier_or_ucn(var lx : FlexLexer) : int {
    let p = unsafe(lx.data + lx.tok.start)
    let len = lx.tok.len
    var ucn = false
    var i = 0
    while (i < len) {
        if (int(unsafe(p[i])) != '\\') {
            i++
            continue
        }
        let u = read_ucn(p, i, len)
        let fault = ucn_fault(u)
        if (fault == UcnFault.incomplete) {
            cut_token(lx, max(i, 1))
            return int(PpTok.OTHER) if (i == 0)
            break
        }
        let ends = fault != UcnFault.none || unicode_space(u.cp)
        if (ends && i > 0) {
            cut_token(lx, i)
            break
        }
        if (i == 0 && (ends || !in_ranges(ANNEX_D, u.cp) || in_ranges(ANNEX_D2, u.cp))) {
            cut_token(lx, fault == UcnFault.overflow ? 1 : u.stop)
            return int(fault != UcnFault.none ? PpTok.BAD_UCN : PpTok.OTHER)
        }
        ucn = true
        i = u.stop
    }
    intern(lx)
    return int(ucn ? PpTok.UCN_IDENTIFIER : PpTok.IDENTIFIER)
}

//! the pp-number rule's token, as clang lexes it: a UCN - numeric or named - continues the number
//! unless clang refuses it (`UcnFault`) or it names Unicode whitespace, which end the number before
//! its backslash
[arch(at="ARCHITECTURE_UCN.md#pp-ucn-names")]
def private pp_number(var lx : FlexLexer) : int {
    let p = unsafe(lx.data + lx.tok.start)
    let len = lx.tok.len
    var i = 0
    while (i < len) {
        if (int(unsafe(p[i])) != '\\') {
            i++
            continue
        }
        let u = read_ucn(p, i, len)
        if (ucn_fault(u) != UcnFault.none || unicode_space(u.cp)) {
            cut_token(lx, i)
            break
        }
        i = u.stop
    }
    return int(PpTok.PP_NUMBER)
}

// whether the `len` bytes at `p` hold a backslash, which only a UCN puts in an identifier
def private has_backslash(p : uint8 const?; len : int) : bool {
    for (i in range(len)) {
        return true if (int(unsafe(p[i])) == '\\')
    }
    return false
}

//! The name the identifier spelled by the `len` bytes at `p` stands for, into `lx.name` with a zero
//! after it: each UCN the code point it names in UTF-8 (C11 6.4.3) - `\uXXXX`, `\UXXXXXXXX`, the
//! delimited `\u{...}` and the named `\N{...}` clang reads - one past U+10FFFF nothing, as clang's
//! identifier drops a code point UTF-8 cannot spell, the other bytes as they are. False when a UCN
//! names what an identifier cannot hold - a character below U+00A0, a surrogate - or a name clang
//! does not know: such a name keeps its bytes.
[arch(at="ARCHITECTURE.md#pp-tokens")]
def private decode_name(var lx : PpLexer; p : uint8 const?; len : int) : bool {
    lx.name |> clear()
    lx.name |> reserve(len + 1)
    var i = 0
    while (i < len) {
        let c = int(unsafe(p[i]))
        if (c != '\\' || i + 1 >= len) {
            lx.name |> push(uint8(c))
            i++
            continue
        }
        let u = read_ucn(p, i, len)
        return false if (ucn_fault(u) != UcnFault.none)
        if (u.cp <= 0x10FFFFu) {
            pp_put_utf8(lx.name, u.cp)
        }
        i = u.stop
    }
    lx.name |> push(0u8)
    return true
}

//! The symbol of the zero-ended name at `p`, read in place and copied only when the interner has not
//! seen it.
def private intern_view(var lx : PpLexer; p : uint8 const?) : int {
    let view = unsafe(reinterpret<string>(p))
    let known = symbol_count(lx.flex.syms)
    let id = intern_name(lx.flex.syms, view)
    if (id == known) {
        lx.flex.syms.names[id] = clone_string(view)
    }
    return id
}

//! the symbol of the identifier spelled with a UCN just scanned (`t`, its bytes interned by the
//! scanner) by its name, the UTF-8 `decode_name` gives, so `caf\u00e9` and `café` are one symbol,
//! as clang and C11 6.4.3 make them; its bytes' symbol when a UCN 6.4.3p2 forbids is in it
[arch(at="ARCHITECTURE.md#pp-tokens")]
def private ucn_symbol(var lx : PpLexer; t : FlexToken) : int {
    return t.sym if (!decode_name(lx, unsafe(lx.flex.data + t.start), t.len))
    return intern_view(lx, unsafe(addr(lx.name[0])))
}

//! The symbol of the identifier spelled by `bytes[at ..]` - a pasted or destringized name - by its
//! name, as the lexer interns one (`ucn_symbol`); the name is read in place, and copied only
//! when the interner has not seen it.
[arch(at="ARCHITECTURE.md#pp-tokens")]
def pp_intern_spelling(var lx : PpLexer; var bytes : array<uint8>; at : int) : int {
    let len = length(bytes) - at
    bytes |> push(0u8)
    let p = unsafe(addr(bytes[at]))
    var id = -1
    if (has_backslash(p, len) && decode_name(lx, p, len)) {
        id = intern_view(lx, unsafe(addr(lx.name[0])))
    } else {
        id = intern_view(lx, p)
    }
    bytes |> resize(at + len)
    return id
}

//! The byte length of symbol `sym`'s name: shorter than its identifier's spelling when a UCN spells it.
def pp_symbol_length(lx : PpLexer; sym : int) : int => lx.flex.syms.entries[sym].len

//! the scanner of preprocessing tokens over a buffer past translation phase 2; a header name only in
//! the HEADER condition, which `pp_next_header_name` switches on for one token
[arch(at="ARCHITECTURE.md#pp-tokens"), flex(flags = true)]
def private pp_scan(var lx : FlexLexer) : bool {  // nolint:STYLE038 - a rule list is one function by construction
    condition("HEADER", inclusive) {
        rule("<[^>\\n]+>") {
            lx |> emit(PpTok.HEADER_NAME)
        }
        rule("\"[^\"\\n]*\"") {
            lx |> emit(PpTok.HEADER_NAME)
        }
    }
    rule("[ \\t\\v\\f\\r\\n\\x00]+") {
    }
    rule("//[^\\n]*") {
    }
    rule("/\\*") {
        skip_comment(lx)
    }
    rule("(?:[a-zA-Z_$\\u00A8\\u00AA\\u00AD\\u00AF\\u00B2-\\u00B5\\u00B7-\\u00BA\\u00BC-\\u00BE\\u00C0-\\u00D6\\u00D8-\\u00F6\\u00F8-\\u00FF\\u0100-\\u02FF\\u0370-\\u167F\\u1681-\\u180D\\u180F-\\u1DBF\\u1E00-\\u1FFF\\u200B-\\u200D\\u202A-\\u202E\\u203F-\\u2040\\u2054\\u2060-\\u206F\\u2070-\\u20CF\\u2100-\\u218F\\u2460-\\u24FF\\u2776-\\u2793\\u2C00-\\u2DFF\\u2E80-\\u2FFF\\u3004-\\u3007\\u3021-\\u302F\\u3031-\\u303F\\u3040-\\uD7FF\\uF900-\\uFD3D\\uFD40-\\uFDCF\\uFDF0-\\uFE1F\\uFE30-\\uFE44\\uFE47-\\uFFFD\\U00010000-\\U0001FFFD\\U00020000-\\U0002FFFD\\U00030000-\\U0003FFFD\\U00040000-\\U0004FFFD\\U00050000-\\U0005FFFD\\U00060000-\\U0006FFFD\\U00070000-\\U0007FFFD\\U00080000-\\U0008FFFD\\U00090000-\\U0009FFFD\\U000A0000-\\U000AFFFD\\U000B0000-\\U000BFFFD\\U000C0000-\\U000CFFFD\\U000D0000-\\U000DFFFD\\U000E0000-\\U000EFFFD]|\\\\u[0-9a-fA-F]\{4\}|\\\\U[0-9a-fA-F]\{8\}|\\\\u\\\{[0-9a-fA-F]+\\\}|\\\\N\\\{[^}\\n]*\\\})(?:[a-zA-Z_$0-9\\u0080-\\u0084\\u0086-\\u009F\\u00A1-\\u167F\\u1681-\\u180D\\u180F-\\u1FFF\\u200B-\\u2027\\u202A-\\u202E\\u2030-\\u205E\\u2060-\\u2FFF\\u3001-\\uD7FF\\uE000-\\U0010FFFF]|\\\\u[0-9a-fA-F]\{4\}|\\\\U[0-9a-fA-F]\{8\}|\\\\u\\\{[0-9a-fA-F]+\\\}|\\\\N\\\{[^}\\n]*\\\})*") {
        lx |> emit(identifier_or_ucn(lx))
    }
    rule("\\.?[0-9](?:[0-9a-zA-Z_.\\u0080-\\u0084\\u0086-\\u009F\\u00A1-\\u167F\\u1681-\\u180D\\u180F-\\u1FFF\\u200B-\\u2027\\u202A-\\u202E\\u2030-\\u205E\\u2060-\\u2FFF\\u3001-\\uD7FF\\uE000-\\U0010FFFF]|\\\\u[0-9a-fA-F]\{4\}|\\\\U[0-9a-fA-F]\{8\}|\\\\u\\\{[0-9a-fA-F]+\\\}|\\\\N\\\{[^}\\n]*\\\}|[eEpP][+\\-])*") {
        lx |> emit(pp_number(lx))
    }
    rule("[uUL]?'(?:[^'\\\\\\n]|\\\\[^\\n])+'") {
        lx |> emit(PpTok.CHAR_CONSTANT)
    }
    rule("(?:u8|[uUL])?\"(?:[^\"\\\\\\n]|\\\\[^\\n])*\"") {
        lx |> emit(PpTok.STRING_LITERAL)
    }
    rule("[uUL]?'(?:[^'\\\\\\n]|\\\\[^\\n])*\\\\?|(?:u8|[uUL])?\"(?:[^\"\\\\\\n]|\\\\[^\\n])*\\\\?|[uUL]?''") {
        lx |> emit(PpTok.OTHER)
    }
    rule("(?:u8|[uUL])?R\"") {
        lx |> emit(raw_string(lx))
    }
    rule("\\.\\.\\.") {
        lx |> emit(PpTok.ELLIPSIS)
    }
    rule("->") {
        lx |> emit(PpTok.ARROW)
    }
    rule("\\+\\+") {
        lx |> emit(PpTok.INC)
    }
    rule("--") {
        lx |> emit(PpTok.DEC)
    }
    rule("<<") {
        lx |> emit(PpTok.SHL)
    }
    rule(">>") {
        lx |> emit(PpTok.SHR)
    }
    rule("<=") {
        lx |> emit(PpTok.LE)
    }
    rule(">=") {
        lx |> emit(PpTok.GE)
    }
    rule("==") {
        lx |> emit(PpTok.EQ)
    }
    rule("!=") {
        lx |> emit(PpTok.NE)
    }
    rule("&&") {
        lx |> emit(PpTok.AND_AND)
    }
    rule("\\|\\|") {
        lx |> emit(PpTok.OR_OR)
    }
    rule("\\*=") {
        lx |> emit(PpTok.MUL_ASSIGN)
    }
    rule("/=") {
        lx |> emit(PpTok.DIV_ASSIGN)
    }
    rule("%=") {
        lx |> emit(PpTok.MOD_ASSIGN)
    }
    rule("\\+=") {
        lx |> emit(PpTok.ADD_ASSIGN)
    }
    rule("-=") {
        lx |> emit(PpTok.SUB_ASSIGN)
    }
    rule("<<=") {
        lx |> emit(PpTok.SHL_ASSIGN)
    }
    rule(">>=") {
        lx |> emit(PpTok.SHR_ASSIGN)
    }
    rule("&=") {
        lx |> emit(PpTok.AND_ASSIGN)
    }
    rule("\\^=") {
        lx |> emit(PpTok.XOR_ASSIGN)
    }
    rule("\\|=") {
        lx |> emit(PpTok.OR_ASSIGN)
    }
    rule("::") {
        lx |> emit(PpTok.COLONCOLON)
    }
    rule("##|%:%:") {
        lx |> emit(PpTok.HASHHASH)
    }
    rule("<:") {
        lx |> emit(PpTok.LBRACKET)
    }
    rule(":>") {
        lx |> emit(PpTok.RBRACKET)
    }
    rule("<%") {
        lx |> emit(PpTok.LBRACE)
    }
    rule("%>") {
        lx |> emit(PpTok.RBRACE)
    }
    rule("%:") {
        lx |> emit(PpTok.HASH)
    }
    rule("[\\[\\]()\{\}.&*+\\-~!/%<>^|?:;=,#]") {
        lx |> emit(int(unsafe(lx.data[lx.tok.start])))
    }
    rule(".") {
        lx |> emit(PpTok.OTHER)
    }
    rule("[\\x80-\\xFF]") {
        lx |> emit(PpTok.INVALID_BYTE)
    }
}

//! the cursor moved on to `stop`, line and column following the newlines it passes
def private advance(var lx : FlexLexer; stop : int) {
    for (i in range(lx.pos, stop)) {
        if (unsafe(lx.data[i]) == '\n'u8) {
            lx.line++
            lx.col = 1
        } else {
            lx.col++
        }
    }
    lx.pos = stop
}

//! the `/*` rule: the comment skipped to its `*/`, `prev_end_line` moved by the lines it spans so
//! it is one space; with no `*/` the scanner stops at the file's end as failed, `tok` still the `/*`
[arch(at="ARCHITECTURE.md#pp-flags")]
def private skip_comment(var lx : FlexLexer) {
    let close = find(lx.bytes, "*/", lx.pos)
    if (close < 0) {
        advance(lx, lx.len)
        lx.failed = true
        lx.err = "unterminated /* comment"
        return
    }
    let line = lx.line
    advance(lx, close + 2)
    lx.prev_end_line += lx.line - line
}

//! a raw string delimiter's character: a printable ASCII byte but a blank, `(`, `)` and `\\`
def private is_raw_delimiter_byte(b : int) : bool => b > ' ' && b < 127 && b != '(' && b != ')' && b != '\\'

//! the end of the raw string delimiter opening at `open`: the first byte no delimiter takes, or the
//! 17th
def private raw_delimiter_end(lx : FlexLexer; open : int) : int {
    var paren = open
    while (paren < lx.len && paren - open < 16 && is_raw_delimiter_byte(int(unsafe(lx.data[paren])))) {
        paren++
    }
    return paren
}

//! the `R"` rule: the token run on to the end of its raw string - STRING_LITERAL past its `)delim"`,
//! BAD_RAW_STRING past the next `"` when the delimiter is malformed or to the file's end when nothing
//! closes it
[arch(at="ARCHITECTURE.md#pp-tokens")]
def private raw_string(var lx : FlexLexer) : int {
    let open = lx.pos
    let paren = raw_delimiter_end(lx, open)
    var kind = int(PpTok.BAD_RAW_STRING)
    var stop = lx.len
    if (paren < lx.len && unsafe(lx.data[paren]) == '('u8) {
        let delim = paren - open
        var close = find(lx.bytes, ')', paren + 1)
        while (close >= 0 && close + delim < lx.len) {
            if (unsafe(lx.data[close + delim + 1]) == '"'u8 && same_bytes(lx, open, close + 1, delim)) {
                kind = int(PpTok.STRING_LITERAL)
                stop = close + delim + 2
                break
            }
            close = find(lx.bytes, ')', close + 1)
        }
    } else {
        stop = refused_raw_string_end(lx, open)
    }
    advance(lx, stop)
    lx.tok.len = stop - lx.tok.start
    return kind
}

//! where a raw string clang refuses ends, its delimiter opening at `open`: past the next `"`, or at
//! the file's end
def private refused_raw_string_end(lx : FlexLexer; open : int) : int {
    let quote = find(lx.bytes, '"', open)
    return quote >= 0 && quote < lx.len ? quote + 1 : lx.len
}

//! the `count` bytes at `a` equal those at `b`
def private same_bytes(lx : FlexLexer; a, b, count : int) : bool {
    for (i in range(count)) {
        return false if (unsafe(lx.data[a + i]) != unsafe(lx.data[b + i]))
    }
    return true
}

//! the length of the line splice whose backslash is at `at` - the backslash, horizontal blanks,
//! then a newline (`\n`, `\r\n` or a lone `\r`) - or 0 when none is there; blanks between the two
//! are clang's and gcc's extension
def private splice_length(bytes : array<uint8>; at, len : int) : int {
    var i = at + 1
    while (i < len && (bytes[i] == ' 'u8 || bytes[i] == '\t'u8 || bytes[i] == '\f'u8 || bytes[i] == '\v'u8)) {
        i++
    }
    if (i < len && bytes[i] == '\r'u8) {
        return (i + 1 < len && bytes[i + 1] == '\n'u8 ? i + 2 : i + 1) - at
    }
    return i < len && bytes[i] == '\n'u8 ? i + 1 - at : 0
}

//! the byte at `at` is a `\r` no `\n` follows, a newline to clang
def private is_lone_cr(bytes : array<uint8>; at, len : int) : bool =>
    bytes[at] == '\r'u8 && (at + 1 >= len || bytes[at + 1] != '\n'u8)

//! `bytes` past translation phases 1 and 2 in a new buffer - every line splice removed, every lone
//! `\r` a `\n` - and the table mapping it back to the file; `first` is the first byte they change
[arch(at="ARCHITECTURE.md#pp-phases")]
def private rewritten(bytes : array<uint8>; len, first : int; var splices : array<PpSplice>; var lone_crs : array<int>; var removed : array<uint8>) : array<uint8> {
    var out : array<uint8>
    out |> reserve(len + 1)
    for (i in range(first)) {
        out |> push(bytes[i])
    }
    var at = first
    while (at < len) {
        let n = bytes[at] == '\\'u8 ? splice_length(bytes, at, len) : 0
        if (n > 0) {
            splices |> push(PpSplice(at = length(out), from = at, orig = at + n))
            removed |> reserve(length(removed) + n)
            for (i in range(at, at + n)) {
                removed |> push(bytes[i])
            }
            at += n
        } else {
            if (is_lone_cr(bytes, at, len)) {
                lone_crs |> push(length(out))
                out |> push('\n'u8)
            } else {
                out |> push(bytes[at])
            }
            at++
        }
    }
    return <- out
}

//! the first byte of `bytes[0 .. len)` translation phases 1 and 2 change - the backslash of a line
//! splice or a lone `\r` - or -1 when they change none
def private first_rewrite(bytes : array<uint8>; len : int) : int {
    var first = -1
    var at = find(bytes, '\\', 0)
    while (at >= 0 && at < len) {
        if (splice_length(bytes, at, len) > 0) {
            first = at
            break
        }
        at = find(bytes, '\\', at + 1)
    }
    at = find(bytes, '\r', 0)
    while (at >= 0 && at < len && (first < 0 || at < first)) {
        return at if (is_lone_cr(bytes, at, len))
        at = find(bytes, '\r', at + 1)
    }
    return first
}

def private has_bom(bytes : array<uint8>) : bool =>
    length(bytes) >= 3 && bytes[0] == 0xEFu8 && bytes[1] == 0xBBu8 && bytes[2] == 0xBFu8

//! Open the file `file` (an id the caller numbers) for lexing; `bytes` is the file as read, taken
//! over without a copy when it holds no line splice and no lone `\r` - one byte of spare capacity past its end (as
//! `pp_read_file` leaves) keeps the scanner's end zero from reallocating it. Translation phases 1
//! and 2 happen here: a UTF-8 byte order mark is skipped and the line splices are removed into a
//! working buffer, a lone `\r` turned into the newline it is. The interner and the diagnostics stay
//! from the previous file.
[arch(at="ARCHITECTURE.md#pp-phases")]
def pp_open(var lx : PpLexer; var bytes : array<uint8>; file : int; name : string = "") {
    flex_open(lx.flex, "", name)
    lx.file = file
    lx.tok = PpToken(sym = -1)
    lx.applied = 0
    lx.splices |> clear()
    lx.lone_crs |> clear()
    lx.removed |> clear()
    lx.restored = 0
    let len = length(bytes)
    let first = first_rewrite(bytes, len)
    if (first < 0) {
        lx.flex.bytes <- bytes
    } else {
        lx.flex.bytes <- rewritten(bytes, len, first, lx.splices, lx.lone_crs, lx.removed)
    }
    lx.flex.len = length(lx.flex.bytes)
    lx.flex.bytes |> push(0u8)
    lx.flex.data = unsafe(addr(lx.flex.bytes[0]))
    if (has_bom(lx.flex.bytes)) {
        lx.flex.pos = 3
        lx.flex.col = 4
        lx.flex.prev_end = 3
    }
}

//! `pp_open` over the bytes of `text`, copied once.
def pp_open_text(var lx : PpLexer; text : string; file : int; name : string = "") {
    var bytes : array<uint8>
    bytes |> reserve(length(text) + 1)
    peek_data(text) $(chars) {
        for (c in chars) {
            bytes |> push(c)
        }
    }
    pp_open(lx, bytes, file, name)
}

//! The bytes of the file at `path`, with the spare byte `pp_open` wants; false when it cannot be read.
def pp_read_file(path : string; var bytes : array<uint8>) : bool {
    var ok = false
    fopen(path, "rb") $(f) {
        return if (f == null)
        let size = int(fstat(f).size)
        bytes |> reserve(size + 1)
        bytes |> resize(size)
        ok = size == 0 || fread(f, bytes) == size
    }
    return ok
}

//! the original offset, line and column of the working-buffer token `t`, and its length in the file;
//! a token right after a splice starts at that splice's backslash, as clang places it
[arch(at="ARCHITECTURE.md#pp-phases")]
def private placed(var lx : PpLexer; t : FlexToken) {
    let count = length(lx.splices)
    while (lx.applied < count && lx.splices[lx.applied].at < t.start) {
        lx.applied++
    }
    var end_k = lx.applied
    let stop = t.start + t.len
    while (end_k < count && lx.splices[end_k].at < stop) {
        end_k++
    }
    let k = lx.applied
    let at_splice = k < count && lx.splices[k].at == t.start
    let shift = k > 0 ? lx.splices[k - 1].orig - lx.splices[k - 1].at : 0
    lx.tok.offset = at_splice ? lx.splices[k].from : t.start + shift
    lx.tok.len = stop + (end_k > 0 ? lx.splices[end_k - 1].orig - lx.splices[end_k - 1].at : 0) - lx.tok.offset
    lx.tok.line = t.line + k
    let line_start = t.start - (t.col - 1)
    lx.tok.col = k > 0 && lx.splices[k - 1].at >= line_start ? lx.tok.offset - lx.splices[k - 1].orig + 1 : t.col
}

//! The place `shift` bytes of its spelling past the first byte of a token of the file `lx` reads,
//! placed at `at`: the line splices in the token before that byte moved past, as clang places a
//! character inside a token (`AdvanceToTokenCharacter`); the table is searched, `lx.applied` left.
[arch(at="ARCHITECTURE.md#pp-phases")]
def pp_place_past(lx : PpLexer; at : PpPlace; shift : int) : PpPlace {
    var r = at
    r.offset += shift
    r.col += shift
    return r if (empty(lx.splices) || shift <= 0)
    var buffer = at.offset
    for (sp in lx.splices) {
        if (sp.from == at.offset) {
            buffer = sp.at
            break
        }
        break if (sp.from > at.offset)
        buffer = at.offset - (sp.orig - sp.at)
    }
    let target = buffer + shift
    var crossed = 0
    for (sp in lx.splices) {
        break if (sp.at > target)
        continue if (sp.from < at.offset)
        crossed++
        r.offset = target + (sp.orig - sp.at)
        r.col = r.offset - sp.orig + 1
    }
    r.line = at.line + crossed
    return r
}

//! The place in the file of byte `at` of the working buffer of `lx`: its offset, line and column,
//! the line splices before it counted.
[arch(at="ARCHITECTURE.md#pp-phases")]
def pp_buffer_place(lx : PpLexer; at : int) : PpPlace => buffer_place(lx, at, false)

// `pp_buffer_place`; `at_splice`: a splice removed just before byte `at` not crossed, the place
// the splice's backslash, where clang's lexer starts the character after it
def private buffer_place(lx : PpLexer; at : int; at_splice : bool) : PpPlace {
    var shift = 0
    var spliced = 0
    var line_start = 0
    for (sp in lx.splices) {
        break if (sp.at > at || (at_splice && sp.at == at))
        shift = sp.orig - sp.at
        spliced++
        line_start = sp.orig
    }
    var newlines = 0
    var last = -1
    for (i in range(min(at, lx.flex.len))) {
        if (unsafe(lx.flex.data[i]) == '\n'u8) {
            newlines++
            last = i
        }
    }
    if (last >= 0) {
        var last_shift = 0
        for (sp in lx.splices) {
            break if (sp.at > last)
            last_shift = sp.orig - sp.at
        }
        line_start = max(line_start, last + last_shift + 1)
    }
    let offset = at + shift
    return PpPlace(file = lx.file, offset = offset, line = 1 + newlines + spliced, col = offset - line_start + 1)
}

//! Where clang puts the end of a directive whose last token is `last` (its `eod` token): the
//! newline or carriage return ending the line, past the blanks and the comments after the token,
//! a block comment's own newlines and the line splices counted; a splice right before the newline
//! puts it at the splice's backslash, where clang's lexer starts the character after a splice.
[arch(at="ARCHITECTURE.md#pp-phases")]
def pp_line_end_place(lx : PpLexer; last : PpToken) : PpPlace {
    let end = last.offset + last.len
    var b = end
    for (sp in lx.splices) {
        break if (sp.orig > end)
        b = end - (sp.orig - sp.at)
    }
    let stop = lx.flex.len
    while (b < stop) {
        let c = int(unsafe(lx.flex.data[b]))
        break if (c == '\n' || c == '\r')
        let next = b + 1 < stop ? int(unsafe(lx.flex.data[b + 1])) : 0
        if (c == '/' && next == '*') {
            b += 2
            while (b + 1 < stop && !(unsafe(lx.flex.data[b]) == '*'u8 && unsafe(lx.flex.data[b + 1]) == '/'u8)) {
                b++
            }
            b += 2
        } elif (c == '/' && next == '/') {
            while (b < stop && unsafe(lx.flex.data[b]) != '\n'u8 && unsafe(lx.flex.data[b]) != '\r'u8) {
                b++
            }
        } else {
            b++
        }
    }
    return buffer_place(lx, min(b, stop), true)
}

//! `lx.tok` placed where the scanner's token `t` lies in the file
def private place(var lx : PpLexer; t : FlexToken) {
    if (empty(lx.splices)) {
        lx.tok.offset = t.start
        lx.tok.len = t.len
        lx.tok.line = t.line
        lx.tok.col = t.col
    } else {
        placed(lx, t)
    }
}

//! the diagnostic `what` at the current token
def private diagnose(var lx : PpLexer; what : string) {
    lx.diags |> push(PpDiag(file = lx.file, offset = lx.tok.offset, line = lx.tok.line, col = lx.tok.col, what = what))
}

//! clang's error at the BAD_UCN token `t` just read, the UCN read from its backslash: at that
//! backslash, at the `u` for digits past 32 bits, at the name for a name clang does not know;
//! diagnosed on a directive's line, and but for those two in a skipped group, as clang diagnoses it
[arch(at="ARCHITECTURE.md#pp-tokens")]
def private diagnose_ucn(var lx : PpLexer; t : FlexToken) {
    let u = read_ucn(unsafe(lx.flex.data + t.start), 0, lx.flex.len - t.start)
    let fault = ucn_fault(u)
    if (fault == UcnFault.overflow || fault == UcnFault.unknown_name) {
        let shift = fault == UcnFault.overflow ? 1 : 3
        diagnose(lx, fault == UcnFault.overflow ? "hex escape sequence out of range"
                 : "'{pp_printable_name(unsafe(lx.flex.data + t.start), 3, u.stop - 1)}' is not a valid Unicode character name")
        lx.diags[length(lx.diags) - 1].offset += shift
        lx.diags[length(lx.diags) - 1].col += shift
    } elif (fault == UcnFault.control) {
        diagnose(lx, "universal character name refers to a control character")
    } elif (fault == UcnFault.basic) {
        diagnose(lx, "character '{to_char(int(u.cp))}' cannot be specified by a universal character name")
    } else {
        diagnose(lx, "invalid universal character")
    }
    lx.diags[length(lx.diags) - 1].on_lines = true
    lx.diags[length(lx.diags) - 1].when_skipped = fault != UcnFault.overflow && fault != UcnFault.unknown_name
}

// a byte as clang's diagnostic prints it: a printable ASCII byte and a blank as itself, another
// ASCII byte as its code point, a byte past ASCII in hex
def private raw_delimiter_char(b : int) : string {
    return "<{fmt(":02X", b)}>" if (b >= 0x80)
    return to_char(b) if ((b >= ' ' && b < 0x7F) || b == '\t' || b == '\n' || b == '\v' || b == '\f' || b == '\r')
    return "<U+{fmt(":04X", b)}>"
}

// the code point of the UTF-8 character at `p[i]`, before `stop`, and its length; length 0 when the
// bytes there start no well-formed one (Unicode table 3-7)
def private utf8_char(p : uint8 const?; i, stop : int) : int2 {
    let b = uint(unsafe(p[i]))
    return int2(int(b), 1) if (b < 0x80u)
    let n = b >= 0xC2u && b <= 0xDFu ? 2 : b >= 0xE0u && b <= 0xEFu ? 3 : b >= 0xF0u && b <= 0xF4u ? 4 : 0
    return int2(0, 0) if (n == 0 || i + n > stop)
    let lo = b == 0xE0u ? 0xA0u : b == 0xF0u ? 0x90u : 0x80u
    let hi = b == 0xEDu ? 0x9Fu : b == 0xF4u ? 0x8Fu : 0xBFu
    var cp = b & (0x7Fu >> uint(n))
    for (k in range(1, n)) {
        let c = uint(unsafe(p[i + k]))
        return int2(0, 0) if (c < (k == 1 ? lo : 0x80u) || c > (k == 1 ? hi : 0xBFu))
        cp = (cp << 6u) | (c & 0x3Fu)
    }
    return int2(int(cp), n)
}

//! The offset of the first byte of `p[from .. stop)` that starts no well-formed UTF-8 character, by
//! the lexer's own reading (`utf8_char`); `stop` when there is none.
def pp_first_invalid_utf8(p : uint8 const?; from, stop : int) : int {
    var i = from
    while (i < stop) {
        let n = utf8_char(p, i, stop).y
        return i if (n == 0)
        i += n
    }
    return stop
}

//! Whether the bytes `p[0 .. len)` are well-formed UTF-8 throughout (`pp_first_invalid_utf8`).
def pp_valid_utf8(p : uint8 const?; len : int) : bool => pp_first_invalid_utf8(p, 0, len) == len

// whether clang's diagnostics print code point `cp`, U+0080 or past, as `<U+XXXX>` (`UCN_ESCAPED_RANGES`)
def private escaped_code_point(cp : uint) : bool {
    var lo = 0
    var hi = length(UCN_ESCAPED_RANGES) - 1
    while (lo < hi) {
        let mid = (lo + hi + 1) / 2
        if (UCN_ESCAPED_RANGES[mid].x <= cp) {
            lo = mid
        } else {
            hi = mid - 1
        }
    }
    return cp >= UCN_ESCAPED_RANGES[lo].x && cp <= UCN_ESCAPED_RANGES[lo].y
}

//! The bytes `p[from .. stop)` as clang's diagnostic prints source text in its message
//! (`pushEscapedString`): an ASCII byte as `raw_delimiter_char` prints it, a code point
//! `UCN_ESCAPED_RANGES` holds - a control, a separator past U+0020's, a private-use, a surrogate or
//! an unassigned one - as `<U+XXXX>`, any other as itself, and a byte that starts no UTF-8
//! character as `<XX>`. Every diagnostic quoting source bytes prints them through it.
[arch(at="ARCHITECTURE_UCN.md#pp-ucn-printing")]
def pp_printable_name(p : uint8 const?; from, stop : int) : string {
    return build_string() $(var out) {
        var i = from
        while (i < stop) {
            let c = utf8_char(p, i, stop)
            let cp = c.x
            if (c.y == 0) {
                out |> write(raw_delimiter_char(int(unsafe(p[i]))))
                i++
                continue
            }
            if (c.y == 1) {
                out |> write(raw_delimiter_char(cp))
            } elif (escaped_code_point(uint(cp))) {
                out |> write("<U+{fmt(":04X", cp)}>")
            } else {
                for (k in range(c.y)) {
                    out |> write_char(int(unsafe(p[i + k])))
                }
            }
            i += c.y
        }
    }
}

//! The bytes of `s` as clang's diagnostic prints source text in its message (`pp_printable_name`).
def pp_printable_text(s : string) : string => empty(s) ? "" : pp_printable_name(unsafe(reinterpret<uint8 const?>(s)), 0, length(s))

// the offset just past the first `"` of the string literal token `t`
def private literal_open(lx : PpLexer; t : FlexToken) : int {
    var open = t.start
    while (unsafe(lx.flex.data[open]) != '"'u8) {
        open++
    }
    return open + 1
}

// the working-buffer offset of the first line splice in the raw string delimiter opening at `open`,
// up to `stop`, the byte ending it, or -1; clang reads a raw string before translation phase 2, so a
// splice there is its backslash
def private delimiter_splice(lx : PpLexer; open, stop : int) : int {
    for (s in lx.splices) {
        return s.at if (s.at >= open && s.at <= stop)
        break if (s.at > stop)
    }
    return -1
}

//! the raw string token just read, whose delimiter a line splice breaks, made clang's refused one:
//! OTHER through the next `"`, the scanner reading on from there, and clang's error
[arch(at="ARCHITECTURE.md#pp-tokens")]
def private refuse_spliced_raw_string(var lx : PpLexer) {
    let t & = unsafe(lx.flex.tok)
    let stop = refused_raw_string_end(lx.flex, literal_open(lx, t))
    lx.flex.pos = t.start
    lx.flex.line = t.line
    lx.flex.col = t.col
    advance(lx.flex, stop)
    lx.flex.tok.len = stop - t.start
    lx.flex.prev_end = stop
    lx.flex.prev_end_line = lx.flex.col == 1 ? lx.flex.line - 1 : lx.flex.line
    lx.tok.kind = int(PpTok.OTHER)
    place(lx, t)
    diagnose_raw_string(lx, t)
}

//! clang's error at the BAD_RAW_STRING token `t` just read, on a directive's line too: at the byte
//! ending a malformed delimiter - a line splice's backslash, a lone `\r` as itself - or at the token
//! when no `)delim"` closes it
[arch(at="ARCHITECTURE.md#pp-tokens")]
def private diagnose_raw_string(var lx : PpLexer; t : FlexToken) {
    let open = literal_open(lx, t)
    var stop = raw_delimiter_end(lx.flex, open)
    var b = int(unsafe(lx.flex.data[stop]))
    let splice = delimiter_splice(lx, open, stop)
    if (splice >= 0) {
        stop = splice
        b = '\\'
    } elif (b == '\n' && has_value(lx.lone_crs, stop)) {
        b = '\r'
    }
    if (b == '(') {
        diagnose(lx, "raw string missing terminating delimiter ){slice(lx.flex.bytes, open, stop)}\"")
    } else {
        let what = (stop - open == 16 ? "raw string delimiter longer than 16 characters"
                    : b == '\n' ? "invalid newline character in raw string delimiter"
                    : "invalid character '{raw_delimiter_char(b)}' in raw string delimiter")
        let token_place = lx.tok
        var at = t
        at.start = stop
        at.len = 0
        at.col = t.col + stop - t.start
        place(lx, at)
        diagnose(lx, "{what}; use PREFIX( )PREFIX to delimit raw string")
        lx.tok = token_place
    }
    lx.diags[length(lx.diags) - 1].on_lines = true
}

// whether the string literal token `t` is a raw string whose delimiter a line splice breaks
def private is_spliced_raw_string(lx : PpLexer; t : FlexToken) : bool {
    let open = literal_open(lx, t)
    return unsafe(lx.flex.data[open - 2]) == 'R'u8 && delimiter_splice(lx, open, raw_delimiter_end(lx.flex, open)) >= 0
}

// whether the string literal token `t` is a raw string: its own `R` right before its first `"`
def private is_raw_string(lx : PpLexer; t : FlexToken) : bool {
    let open = literal_open(lx, t)
    return open - 2 >= t.start && unsafe(lx.flex.data[open - 2]) == 'R'u8
}

// whether the raw string token `t` has a delimiter clang takes, `(` after it and no line splice in it
def private has_whole_delimiter(lx : PpLexer; t : FlexToken) : bool {
    let open = literal_open(lx, t)
    let paren = raw_delimiter_end(lx.flex, open)
    return paren < lx.flex.len && unsafe(lx.flex.data[paren]) == '('u8 && delimiter_splice(lx, open, paren) < 0
}

// the raw string token `t` read again in the file's own bytes from working-buffer offset `from`: the
// bytes the line splices from there removed are put back before the byte they precede and a lone
// `\r` is itself, until `)delim"` closes it there - its delimiter whole, `from` past its `(` - or,
// its delimiter malformed (`delim` -1, `from` past its `R"`), until the next `"`, as clang's lexer
// reads on in raw bytes; `stop` is the working-buffer offset past that `"`, -1 when nothing closes
// it, `splices` the table entries it passed
def private raw_string_as_written(lx : PpLexer; from, delim : int) : tuple<body : array<uint8>; stop : int; splices : int; crs : int> {
    let open = from - delim - 1
    var body : array<uint8>
    var k = 0
    while (k < length(lx.splices) && lx.splices[k].at < from) {
        k++
    }
    let first = k
    var c = 0
    while (c < length(lx.lone_crs) && lx.lone_crs[c] < from) {
        c++
    }
    let first_cr = c
    var p = from
    while (p < lx.flex.len) {
        while (k < length(lx.splices) && lx.splices[k].at == p) {
            let sp = lx.splices[k]
            let at = sp.from - sp.at + lx.restored
            body |> reserve(length(body) + sp.orig - sp.from)
            for (i in range(at, at + sp.orig - sp.from)) {
                body |> push(lx.removed[i])
            }
            k++
        }
        if (c < length(lx.lone_crs) && lx.lone_crs[c] == p) {
            body |> push('\r'u8)
            c++
        } else {
            body |> push(unsafe(lx.flex.data[p]))
        }
        p++
        let n = length(body)
        if (delim < 0 && body[n - 1] == '"'u8) {
            return <- (body <- body, stop = p, splices = k - first, crs = c - first_cr)
        } elif (delim >= 0 && n >= delim + 2 && body[n - 1] == '"'u8 && body[n - delim - 2] == ')'u8) {
            var closes = true
            for (i in range(delim)) {
                if (body[n - delim - 1 + i] != unsafe(lx.flex.data[open + i])) {
                    closes = false
                    break
                }
            }
            return <- (body <- body, stop = p, splices = k - first, crs = c - first_cr) if (closes)
        }
    }
    return <- (body <- body, stop = -1, splices = k - first, crs = c - first_cr)
}

//! the raw string token just read, whose delimiter no splice breaks, made the token clang reads in
//! the file's own bytes, which translation phases 1 and 2 do not touch inside it: the line splices
//! and lone `\r`s of its body put back into the working buffer, which holds the room since it never
//! outgrows the file, the table entries they had dropped and the later ones moved; the scanner reads
//! on past its `)delim"`; a raw string no `)delim"` closes there is clang's refused one, the file's
//! own bytes to its end
[arch(at="ARCHITECTURE.md#pp-tokens")]
def private read_raw_string_as_written(var lx : PpLexer) {
    var t & = unsafe(lx.flex.tok)
    let open = literal_open(lx, t)
    let paren = raw_delimiter_end(lx.flex, open)
    var r <- raw_string_as_written(lx, paren + 1, paren - open)
    if (r.stop < 0) {
        r.stop = lx.flex.len
        t.kind = int(PpTok.BAD_RAW_STRING)
    } elif (r.splices == 0 && r.crs == 0 && r.stop == t.start + t.len) {
        return
    }
    put_back_as_written(lx, paren + 1, r)
    lx.tok.kind = t.kind
    place(lx, t)
}

//! the raw string token just read whose delimiter clang refuses, OTHER through the next `"` (or to
//! the file's end), made the token clang's lexer spells in the file's own bytes: its line splices and
//! lone `\r`s put back as `read_raw_string_as_written` puts them; its error already raised
[arch(at="ARCHITECTURE.md#pp-tokens")]
def private read_refused_raw_string_as_written(var lx : PpLexer) {
    let t & = unsafe(lx.flex.tok)
    let open = literal_open(lx, t)
    var r <- raw_string_as_written(lx, open, -1)
    if (r.stop < 0) {
        r.stop = lx.flex.len
    }
    let kind = lx.tok.kind
    put_back_as_written(lx, open, r)
    lx.tok.kind = kind
    place(lx, t)
}

// the bytes `r` of the scanner's token read again in the file's own bytes put into the working
// buffer from offset `start` in place of those to `r.stop`, the table entries they had dropped and
// the later ones moved; the scanner reads on past them
def private put_back_as_written(var lx : PpLexer; start : int; var r : tuple<body : array<uint8>; stop : int; splices : int; crs : int>) {
    var t & = unsafe(lx.flex.tok)
    let paren = start - 1
    var first = 0
    while (first < length(lx.splices) && lx.splices[first].at <= paren) {
        first++
    }
    let grow = length(r.body) - (r.stop - paren - 1)
    let old_len = lx.flex.len
    lx.flex.bytes |> resize(old_len + 1 + grow)
    for (i in range(old_len - r.stop + 1)) {
        let from = old_len - i
        lx.flex.bytes[from + grow] = lx.flex.bytes[from]
    }
    for (i in range(length(r.body))) {
        lx.flex.bytes[paren + 1 + i] = r.body[i]
    }
    lx.flex.len += grow
    lx.restored += grow
    lx.splices |> erase(first, r.splices)
    for (k in range(first, length(lx.splices))) {
        lx.splices[k].at += grow
    }
    var kept <- [for (cr in lx.lone_crs); cr >= r.stop ? cr + grow : cr; where cr <= paren || cr >= r.stop]
    lx.lone_crs <- kept
    r.stop += grow
    lx.flex.pos = t.start
    lx.flex.line = t.line
    lx.flex.col = t.col
    for (i in range(t.start, r.stop)) {
        let b = unsafe(lx.flex.data[i])
        if (b == '\n'u8 || (b == '\r'u8 && unsafe(lx.flex.data[i + 1]) != '\n'u8)) {
            lx.flex.line++
            lx.flex.col = 1
        } else {
            lx.flex.col++
        }
    }
    lx.flex.pos = r.stop
    t.len = r.stop - t.start
    lx.flex.prev_end = r.stop
    lx.flex.prev_end_line = lx.flex.line
}

// whether the literal token `t` has an encoding prefix: `L`, `u`, `U` or `u8`, a raw string's too
def private is_prefixed(lx : PpLexer; t : FlexToken) : bool {
    let first = int(unsafe(lx.flex.data[t.start]))
    return first == 'L' || first == 'u' || first == 'U'
}

// clang's compile diagnostic `what` at byte `i` of the scanner's token `t`, which `-E` does not raise:
// placed through the splices - a byte right after one on the line after it, not at its backslash as
// a token is -, a newline of a raw string counted; `lx.tok` kept
def private diagnose_compile_at(var lx : PpLexer; t : FlexToken; i : int; what : string) {
    var at = t
    var line_start = t.start - (t.col - 1)
    for (k in range(t.start, i)) {
        if (unsafe(lx.flex.data[k]) == '\n'u8) {
            at.line++
            line_start = k + 1
        }
    }
    at.start = i
    at.len = 1
    at.col = i - line_start + 1
    let token_place = lx.tok
    place(lx, at)
    var k = lx.applied
    while (k < length(lx.splices) && lx.splices[k].at == i) {
        lx.tok.offset = lx.splices[k].orig
        lx.tok.line++
        lx.tok.col = 1
        k++
    }
    diagnose(lx, what)
    lx.diags[length(lx.diags) - 1].compile = true
    lx.tok = token_place
}

//! clang's compile error for the prefixed literal `t` when a byte of it starts no UTF-8 character:
//! a string literal's at the first such byte, a character constant's at its start, as clang places
//! them; clang's `-E` passes the literal through
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags")]
def private diagnose_literal_encoding(var lx : PpLexer; t : FlexToken) {
    let stop = t.start + t.len
    var i = t.start
    while (i < stop) {
        let n = utf8_char(lx.flex.data, i, stop).y
        if (n == 0) {
            let is_string = t.kind == int(PpTok.STRING_LITERAL)
            diagnose_compile_at(lx, t, is_string ? i : t.start, "illegal character encoding in {is_string ? "string" : "character"} literal")
            lx.diags[length(lx.diags) - 1].literal = true
            return
        }
        i += n
    }
}

// a code point as clang's diagnostic names it, `<U+XXXX>`
def private code_point_name(cp : uint) : string => "<U+{fmt(":04X", cp)}>"

//! clang's lexer warning at each UTF-8 character of the name or pp-number `t` past its first that
//! its homoglyph table holds (`ID_LOOKALIKES`): invisible, or looking like an ASCII symbol; its `-E`
//! warns of none at a name's start and of no UCN; diagnosed on a directive's line too.
[arch(at="ARCHITECTURE_UCN.md#pp-ucn-lookalikes")]
def private diagnose_lookalikes(var lx : PpLexer; t : FlexToken) {
    let p = lx.flex.data
    let stop = t.start + t.len
    var i = t.start + 1
    while (i < stop) {
        if (int(unsafe(p[i])) < 0x80) {
            i++
            continue
        }
        let c = utf8_char(p, i, stop)
        let found = lookalike(uint(c.x))
        if (found >= 0) {
            let shown = ID_LOOKALIKES[found].y == 0u ? "identifier contains Unicode character {code_point_name(uint(c.x))} that is invisible in some environments" : "treating Unicode character {code_point_name(uint(c.x))} as an identifier character rather than as '{to_char(int(ID_LOOKALIKES[found].y))}' symbol"
            let at = pp_place_past(lx, PpPlace(file = lx.file, offset = lx.tok.offset, line = lx.tok.line, col = lx.tok.col), i - t.start)
            lx.diags |> push(PpDiag(file = lx.file, offset = at.offset, line = at.line, col = at.col, what = shown, on_lines = true, warning = true))
        }
        i += max(c.y, 1)
    }
}

// the index of code point `cp` in `ID_LOOKALIKES`, -1 for none
def private lookalike(cp : uint) : int {
    var lo = 0
    var hi = length(ID_LOOKALIKES)
    while (lo < hi) {
        let mid = (lo + hi) / 2
        if (ID_LOOKALIKES[mid].x < cp) {
            lo = mid + 1
        } else {
            hi = mid
        }
    }
    return lo < length(ID_LOOKALIKES) && ID_LOOKALIKES[lo].x == cp ? lo : -1
}

//! clang's compile error at the first character of the name or pp-number `t` past ASCII that
//! Annex D does not admit, a UCN's at its backslash: its `-E` takes the character into the token
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags")]
def private diagnose_name_chars(var lx : PpLexer; t : FlexToken) {
    let p = lx.flex.data
    let stop = t.start + t.len
    var i = t.start
    while (i < stop) {
        let b = int(unsafe(p[i]))
        if (b < 0x80 && b != '\\') {
            i++
            continue
        }
        var cp = 0u
        var next = i + 1
        if (b == '\\') {
            let u = read_ucn(p, i, stop)
            cp = u.cp
            next = u.stop
        } else {
            let c = utf8_char(p, i, stop)
            cp = uint(c.x)
            next = i + max(c.y, 1)
        }
        if (cp >= 0x80u && !in_ranges(ANNEX_D, cp)) {
            diagnose_compile_at(lx, t, i, "character {code_point_name(cp)} not allowed in an identifier")
            return
        }
        i = next
    }
}

//! What clang's lexer says of the backslash at `p[0]`, of the `len` bytes at `p`, when the `u`, `U`
//! or `N` after it spells no UCN, read as clang reads one: `what` empty when it says nothing, else
//! an error or a warning `shift` bytes past the backslash.
struct private UcnFailure {
    what : string
    shift : int
    error : bool
}

// clang's warning that the UCN of kind `kind` at a backslash is delimited but not closed or empty
def private delimited_failure(kind : int; closed : bool) : UcnFailure {
    return UcnFailure(what = (closed ? "empty delimited universal character name; treating as '\\' '{to_char(kind)}' '\{' '\}'"
                                     : "incomplete delimited universal character name; treating as '\\' '{to_char(kind)}' '\{' identifier"))
}

// clang's warning that the UCN at a backslash ends before its digits do
def private incomplete_failure : UcnFailure => UcnFailure(what = "incomplete universal character name; treating as '\\' followed by identifier")

// what clang's `tryReadNamedUCN` says of the `\N` at `p[0]` when no name in braces follows it
def private failed_named_ucn(p : uint8 const?; len : int) : UcnFailure {
    return incomplete_failure() if (len < 3 || int(unsafe(p[2])) != '{')
    var k = 3
    while (k < len && int(unsafe(p[k])) != '}' && int(unsafe(p[k])) != '\n' && int(unsafe(p[k])) != '\r') {
        k++
    }
    return delimited_failure('N', false) if (k == len || int(unsafe(p[k])) != '}')
    return delimited_failure('N', true) if (k == 3)
    return UcnFailure()
}

[arch(at="ARCHITECTURE_UCN.md#pp-ucn-failed")]
def private failed_ucn(p : uint8 const?; len : int) : UcnFailure {
    let kind = len > 1 ? int(unsafe(p[1])) : 0
    return failed_named_ucn(p, len) if (kind == 'N')
    return UcnFailure() if (kind != 'u' && kind != 'U')
    let digits = kind == 'u' ? 4 : 8
    var k = 2
    var delimited = false
    var closed = false
    var count = 0
    var cp = 0u
    while (count != digits || delimited) {
        let c = k < len ? int(unsafe(p[k])) : 0
        if (!delimited && count == 0 && c == '{') {
            delimited = true
            k++
            continue
        }
        if (delimited && c == '}') {
            closed = true
            break
        }
        let v = hex_value(c)
        if (v < 0) {
            break if (!delimited)
            return delimited_failure(kind, false)
        }
        return UcnFailure(what = "hex escape sequence out of range", shift = 1, error = true) if ((cp & 0xF0000000u) != 0u)
        cp = (cp << 4u) | uint(v)
        k++
        count++
    }
    if (count == 0) {
        return delimited_failure(kind, true) if (closed)
        return UcnFailure(what = "\\{to_char(kind)} used with no following hex digits; treating as '\\' followed by identifier")
    }
    return UcnFailure(what = "\\U used with no following hex digits", error = true) if (delimited && kind == 'U')
    return incomplete_failure() if (!delimited && count != digits)
    return UcnFailure()
}

//! clang's lexer diagnostic at the OTHER token `t` when it is a backslash before a `u`, `U` or `N`
//! that spells no UCN (`failed_ucn`): diagnosed on a directive's line too; false for any other token
[arch(at="ARCHITECTURE_UCN.md#pp-ucn-failed")]
def private diagnose_failed_ucn(var lx : PpLexer; t : FlexToken) : bool {
    return false if (t.len != 1 || int(unsafe(lx.flex.data[t.start])) != '\\')
    let f = failed_ucn(unsafe(lx.flex.data + t.start), lx.flex.len - t.start)
    return false if (empty(f.what))
    diagnose(lx, f.what)
    lx.diags[length(lx.diags) - 1].offset += f.shift
    lx.diags[length(lx.diags) - 1].col += f.shift
    lx.diags[length(lx.diags) - 1].on_lines = true
    lx.diags[length(lx.diags) - 1].warning = !f.error
    return true
}

//! clang's lexer warning at the OTHER token `t` when it is a literal no quote closes on its line,
//! or an empty character constant: diagnosed on a directive's line too; false for any other token
[arch(at="ARCHITECTURE_PP.md#pp-diags")]
def private diagnose_open_literal(var lx : PpLexer; t : FlexToken) : bool {
    var open = t.start
    while (open < t.start + t.len && is_alnum(int(unsafe(lx.flex.data[open])))) {
        open++
    }
    return false if (open == t.start + t.len)
    let quote = int(unsafe(lx.flex.data[open]))
    return false if (quote != '"' && quote != '\'')
    let empty_char = quote == '\'' && open + 2 == t.start + t.len && int(unsafe(lx.flex.data[open + 1])) == '\''
    diagnose(lx, empty_char ? "empty character constant" : quote == '"' ? "missing terminating '\"' character" : "missing terminating ' character")
    lx.diags[length(lx.diags) - 1].on_lines = true
    lx.diags[length(lx.diags) - 1].warning = true
    return true
}

//! clang's compile error at the OTHER token `t` when it is one character past ASCII: one Annex D
//! admits past a name's first character is not allowed at its start, Unicode whitespace is clang's
//! whitespace (no error), any other is unexpected. Its `-E` passes them through.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags")]
def private diagnose_other_char(var lx : PpLexer; t : FlexToken) {
    return if (int(unsafe(lx.flex.data[t.start])) < 0x80)
    let cp = uint(utf8_char(lx.flex.data, t.start, t.start + t.len).x)
    return if (pp_unicode_space(cp))
    let what = in_ranges(ANNEX_D, cp) ? "not allowed at the start of an identifier" : ""
    diagnose_compile_at(lx, t, t.start, empty(what) ? "unexpected character {code_point_name(cp)}" : "character {code_point_name(cp)} {what}")
}

//! Read the next token into `lx.tok`; false at the end of the file, `lx.tok.kind` then EOF.
[arch(at="ARCHITECTURE.md#pp-lexer")]
def pp_next(var lx : PpLexer) : bool {
    let t & = unsafe(lx.flex.tok)
    if (!pp_scan(lx.flex)) {
        if (lx.flex.failed) {
            place(lx, t)
            diagnose(lx, lx.flex.err)
            lx.flex.failed = false
        }
        lx.tok.kind = int(PpTok.EOF)
        lx.tok.sym = -1
        return false
    }
    lx.tok.kind = t.kind
    lx.tok.file = lx.file
    lx.tok.sym = t.sym
    if (t.kind == int(PpTok.UCN_IDENTIFIER)) {
        lx.tok.kind = int(PpTok.IDENTIFIER)
        lx.tok.sym = ucn_symbol(lx, t)
    }
    lx.tok.has_space = t.has_space
    lx.tok.at_bol = t.at_bol
    place(lx, t)
    if ((t.kind == int(PpTok.STRING_LITERAL) || t.kind == int(PpTok.BAD_RAW_STRING)) && (!empty(lx.splices) || !empty(lx.lone_crs))
            && is_raw_string(lx, t) && has_whole_delimiter(lx, t)) {
        read_raw_string_as_written(lx)
    }
    if (t.kind == int(PpTok.INVALID_BYTE)) {
        lx.tok.kind = int(PpTok.OTHER)
        diagnose(lx, "source file is not valid UTF-8")
        lx.diags[length(lx.diags) - 1].compile = true
    } elif ((t.kind == int(PpTok.STRING_LITERAL) || t.kind == int(PpTok.CHAR_CONSTANT)) && is_prefixed(lx, t)) {
        diagnose_literal_encoding(lx, t)
    } elif (t.kind == int(PpTok.IDENTIFIER) || t.kind == int(PpTok.UCN_IDENTIFIER) || t.kind == int(PpTok.PP_NUMBER)) {
        diagnose_name_chars(lx, t)
        diagnose_lookalikes(lx, t)
    } elif (t.kind == int(PpTok.OTHER) && !diagnose_open_literal(lx, t) && !diagnose_failed_ucn(lx, t)) {
        diagnose_other_char(lx, t)
    }
    if (t.kind == int(PpTok.BAD_RAW_STRING)) {
        lx.tok.kind = int(PpTok.OTHER)
        diagnose_raw_string(lx, t)
        if ((!empty(lx.splices) || !empty(lx.lone_crs)) && is_raw_string(lx, t) && !has_whole_delimiter(lx, t)) {
            read_refused_raw_string_as_written(lx)
        }
    } elif (t.kind == int(PpTok.STRING_LITERAL) && !empty(lx.splices) && is_spliced_raw_string(lx, t)) {
        refuse_spliced_raw_string(lx)
        read_refused_raw_string_as_written(lx)
    } elif (t.kind == int(PpTok.BAD_UCN)) {
        lx.tok.kind = int(PpTok.OTHER)
        diagnose_ucn(lx, t)
    }
    return true
}

//! The rest of the current line, its bytes up to its newline, no token lexed - a `#error` or
//! `#warning` line, which clang reads so; the scanner reads on from the newline.
[arch(at="ARCHITECTURE_PP.md#pp-poison")]
def pp_rest_of_line(var lx : PpLexer) : string {
    let from = lx.flex.pos
    var stop = from
    while (stop < lx.flex.len && unsafe(lx.flex.data[stop]) != '\n'u8 && unsafe(lx.flex.data[stop]) != '\r'u8) {
        stop++
    }
    advance(lx.flex, stop)
    return slice(lx.flex.bytes, from, stop)
}

//! Where the reader stands: the current token's place, or past the file's last byte once `pp_next`
//! answered false - the line and column after its last newline, through the splices as a token is.
[arch(at="ARCHITECTURE.md#pp-phases")]
def pp_reader_place(lx : PpLexer) : PpPlace {
    if (lx.tok.kind != int(PpTok.EOF)) {
        return PpPlace(file = lx.file, offset = lx.tok.offset, line = lx.tok.line, col = lx.tok.col)
    }
    let count = length(lx.splices)
    let pos = lx.flex.pos
    return PpPlace(file = lx.file, offset = pos, line = lx.flex.line, col = lx.flex.col) if (count == 0)
    let last = lx.splices[count - 1]
    let offset = pos + last.orig - last.at
    let line_start = pos - (lx.flex.col - 1)
    return PpPlace(file = lx.file, offset = offset, line = lx.flex.line + count,
                   col = last.at >= line_start ? offset - last.orig + 1 : lx.flex.col)
}

//! `pp_next` with a header name allowed (C11 6.4.7): `<...>` or `"..."` is one HEADER_NAME token;
//! PP.2 calls it for the token after `#include`.
[arch(at="ARCHITECTURE.md#pp-lexer")]
def pp_next_header_name(var lx : PpLexer) : bool {
    lx.flex.cond = HEADER_COND
    let got = pp_next(lx)
    lx.flex.cond = 0
    return got
}

//! The current token's bytes, line splices removed: a new string on each call.
def pp_spelling(lx : PpLexer) : string {
    let t & = unsafe(lx.flex.tok)
    return slice(lx.flex.bytes, t.start, t.start + t.len)
}

//! The current token's bytes in the working buffer (`pp_buffer_data`): their offset and length,
//! line splices removed.
def pp_token_range(lx : PpLexer) : tuple<start : int; len : int> => (start = lx.flex.tok.start, len = lx.flex.tok.len)

//! The first byte of the working buffer, the file past translation phase 2 with a zero after its
//! last byte; it stays put while the lexer holds the file.
def pp_buffer_data(lx : PpLexer) : uint8 const? => lx.flex.data

//! The current token's bytes, line splices removed, equal `s`; nothing allocated.
def pp_spelling_is(lx : PpLexer; s : string) : bool => text_is(lx.flex, s)

//! The name of symbol `sym`, built on the first call and kept.
def pp_symbol_text(var lx : PpLexer; sym : int) : string => symbol_text(lx.flex.syms, sym)
