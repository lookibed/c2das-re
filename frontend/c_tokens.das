options gen2
options indenting = 4

module c_tokens public

require strings
require math
require daslib/strings_boost
require daslib/algorithm
require pp_directives public
require pp_expand

//! The kind of a C token (C11 6.4, translation phase 7). A punctuator keeps the value `PpTok`
//! gives it; a keyword's kind is 300 and up, grouped so a class of keywords is one range.
enum CTok {
    EOF = 0
    IDENTIFIER = 256
    INT_CONSTANT = 257
    FLOAT_CONSTANT = 258
    CHAR_CONSTANT = 259
    STRING_LITERAL = 260
    UNKNOWN = 261       //!< a pp-token no C token is (a bad byte, `#`, `##`, an open quote): clang's lexer hands it on, its parser refuses it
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
    EXCLAIM = 33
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
    VOID = 300
    CHAR = 301
    SHORT = 302
    INT = 303
    LONG = 304
    FLOAT = 305
    DOUBLE = 306
    SIGNED = 307
    UNSIGNED = 308
    BOOL = 309
    COMPLEX = 310
    CONST = 320
    VOLATILE = 321
    RESTRICT = 322
    ATOMIC = 323
    TYPEDEF = 330
    EXTERN = 331
    STATIC = 332
    AUTO = 333
    REGISTER = 334
    THREAD_LOCAL = 335
    INLINE = 336
    NORETURN = 337
    STRUCT = 340
    UNION = 341
    ENUM = 342
    BREAK = 350
    CASE = 351
    CONTINUE = 352
    DEFAULT = 353
    DO = 354
    ELSE = 355
    FOR = 356
    GOTO = 357
    IF = 358
    RETURN = 359
    SWITCH = 360
    WHILE = 361
    SIZEOF = 370
    ALIGNOF = 371
    GNU_ALIGNOF = 372
    ALIGNAS = 373
    STATIC_ASSERT = 374
    ATTRIBUTE = 375
    ASM = 376
    EXTENSION = 377
    TYPEOF = 378
    VA_ARG = 379
    OFFSETOF = 380
    TYPES_COMPATIBLE = 381
    FUNC_NAME = 382
    GENERIC = 390
    IMAGINARY = 391
    INT128 = 392
    AUTO_TYPE = 393
    LOCAL_LABEL = 394
    REAL_PART = 395
    IMAG_PART = 396
}

//! Every spelling that is a keyword under gnu17, GNU alternates included, beside its kind; the
//! first spelling of a kind names it in messages.
let KEYWORDS <- fixed_array(
    ("void", CTok.VOID), ("char", CTok.CHAR), ("short", CTok.SHORT), ("int", CTok.INT),
    ("long", CTok.LONG), ("float", CTok.FLOAT), ("double", CTok.DOUBLE), ("signed", CTok.SIGNED),
    ("__signed", CTok.SIGNED), ("__signed__", CTok.SIGNED), ("unsigned", CTok.UNSIGNED),
    ("_Bool", CTok.BOOL), ("_Complex", CTok.COMPLEX), ("__complex", CTok.COMPLEX), ("__complex__", CTok.COMPLEX),
    ("const", CTok.CONST), ("__const", CTok.CONST), ("__const__", CTok.CONST),
    ("volatile", CTok.VOLATILE), ("__volatile", CTok.VOLATILE), ("__volatile__", CTok.VOLATILE),
    ("restrict", CTok.RESTRICT), ("__restrict", CTok.RESTRICT), ("__restrict__", CTok.RESTRICT),
    ("_Atomic", CTok.ATOMIC), ("typedef", CTok.TYPEDEF), ("extern", CTok.EXTERN), ("static", CTok.STATIC),
    ("auto", CTok.AUTO), ("register", CTok.REGISTER), ("_Thread_local", CTok.THREAD_LOCAL),
    ("__thread", CTok.THREAD_LOCAL), ("inline", CTok.INLINE), ("__inline", CTok.INLINE),
    ("__inline__", CTok.INLINE), ("_Noreturn", CTok.NORETURN), ("struct", CTok.STRUCT),
    ("union", CTok.UNION), ("enum", CTok.ENUM), ("break", CTok.BREAK), ("case", CTok.CASE),
    ("continue", CTok.CONTINUE), ("default", CTok.DEFAULT), ("do", CTok.DO), ("else", CTok.ELSE),
    ("for", CTok.FOR), ("goto", CTok.GOTO), ("if", CTok.IF), ("return", CTok.RETURN),
    ("switch", CTok.SWITCH), ("while", CTok.WHILE), ("sizeof", CTok.SIZEOF), ("_Alignof", CTok.ALIGNOF),
    ("__alignof__", CTok.GNU_ALIGNOF), ("__alignof", CTok.GNU_ALIGNOF), ("_Alignas", CTok.ALIGNAS),
    ("_Static_assert", CTok.STATIC_ASSERT), ("__attribute__", CTok.ATTRIBUTE),
    ("__attribute", CTok.ATTRIBUTE), ("asm", CTok.ASM), ("__asm", CTok.ASM), ("__asm__", CTok.ASM),
    ("__extension__", CTok.EXTENSION), ("typeof", CTok.TYPEOF), ("__typeof", CTok.TYPEOF),
    ("__typeof__", CTok.TYPEOF), ("__builtin_va_arg", CTok.VA_ARG), ("__builtin_offsetof", CTok.OFFSETOF),
    ("__builtin_types_compatible_p", CTok.TYPES_COMPATIBLE), ("__func__", CTok.FUNC_NAME),
    ("__FUNCTION__", CTok.FUNC_NAME), ("__PRETTY_FUNCTION__", CTok.FUNC_NAME), ("_Generic", CTok.GENERIC),
    ("_Imaginary", CTok.IMAGINARY), ("__int128", CTok.INT128), ("__auto_type", CTok.AUTO_TYPE),
    ("__label__", CTok.LOCAL_LABEL), ("__real__", CTok.REAL_PART), ("__real", CTok.REAL_PART),
    ("__imag__", CTok.IMAG_PART), ("__imag", CTok.IMAG_PART))

//! One C token: its kind and symbol, where its spelling lies - `spelled`, `buffer`, `at` and `len`
//! as the preprocessor's `PpOutToken` has them, but a `scratch` spelling (a pasted or stringified
//! token, or one spelled by its symbol) is `len` bytes at `at` of the unit's own `pool` - and its
//! presumed place: `file` an index of the preprocessor's `names`, `line` and `col`, of the outermost
//! macro name for a token of an expansion. `read_file` and `read_line` place it in the file as read,
//! `#line` and line markers aside, where clang's expansion location puts it; `expanded` marks a
//! token a macro expansion made, `made_by` and `copy` its place in the expansion record
//! (`ARCHITECTURE_EXPAND.md#pp-record`): the call it was handed out under and its argument copy.
struct CToken {
    kind : int
    sym : int       //!< the interned name of an IDENTIFIER or a keyword; -1 for every other kind
    spelled : PpSpelled
    buffer : int
    at : int
    len : int
    file : int      //!< 0 the unit's own name, then each name a file, `#line` or a line marker gives, in order of first sight
    line : int
    col : int
    read_file : int     //!< an index of the preprocessor's `names`; a preprocessed unit's tokens have only their presumed place
    read_line : int
    expanded : bool
    at_bol : bool       //!< the first token of its line as clang's lexer marks it: a comment counts as one space, a line splice joins its lines, an expansion's first token takes its macro name's mark
    call : int = -1     //!< the outermost macro call whose expansion made it, an index of the expansion's `calls`; -1 for none
    made_by : int = -1  //!< the innermost macro call whose expansion made it; -1 for none
    copy : int          //!< an index of the expansion's `copies`; 0 for none
    annot : CAnnot      //!< of an `UNKNOWN` token, the pragma annotation it is
    annot_pragma : int = -1 //!< of a `fp` or `loop` annotation, its entry in the preprocessor's `pragmas`
    system_header : bool //!< its expansion place is a system header's line, as its inclusion read it (`pp_system_line`)
}

//! The annotation token clang's preprocessor hands its parser for a pragma that parser takes: the
//! parser passes it by where clang's does and refuses it as any `CTok.UNKNOWN` token elsewhere.
enum CAnnot {
    none
    pack    //!< a `pack` that acts (not `ignored`)
    fp      //!< a well-formed pragma that sets floating-point options - a `STDC` switch, `FENV_ROUND`, `clang fp`, `float_control` (`PpPragma.scoped_col`, `PpPragma.fp`)
    align   //!< an `align=` that acts (`PpPack.align`)
    ms_struct   //!< a `ms_struct` that acts (`PpPackAction.ms_struct`)
    loop        //!< a well-formed loop hint (`PpPragma.hint`), the tokens of each count it hands clang's parser after it
    hint_end    //!< the end of a loop hint's count clang's parser reads, placed where clang's parser meets it
}

//! A unit's C tokens, an EOF token last, and what reading them needs: the preprocessor that hands
//! out its tokens (and holds the interner, the files and their names), the spellings of pasted and
//! stringified tokens, and the keyword kind of each interned symbol.
struct CUnit {
    pp : Preprocessor
    toks : array<CToken>
    pool : array<uint8>     //!< the `scratch` spellings of `toks`, copied before the next token is read
    splits : array<int>     //!< per `::` read as two `:` tokens, its index among the preprocessor's tokens
    annots : array<int>     //!< per annotation token, the count of the preprocessor's tokens before it
    kind_of_sym : array<int> //!< per symbol, its C kind once known: a keyword's kind or IDENTIFIER; 0 before
    err : string            //!< the first error, `file:line:col: what`; "" when the tokens are clean
    err_at : int            //!< the token `err` belongs to, a loop-hint count's literal; -1 for the EOF the tokens end with
}

//! The bytes of token `t`'s spelling, valid while the unit is.
def c_span(unit : CUnit; t : int) : tuple<data : uint8 const?; len : int> {
    let tok = unit.toks[t]
    if (tok.spelled == PpSpelled.scratch) {
        return (data = unsafe(addr(unit.pool[tok.at])), len = tok.len)
    } elif (tok.spelled == PpSpelled.body) {
        return (data = unsafe(addr(unit.pp.macro_text[tok.at])), len = tok.len)
    }
    return (data = unsafe(pp_buffer_data(unit.pp, tok.buffer) + tok.at), len = tok.len)
}

//! Byte `i` of token `t`'s spelling.
def c_byte(unit : CUnit; t, i : int) : int => int(unsafe(c_span(unit, t).data[i]))

//! The spelling of token `t`.
def c_spelling(unit : CUnit; t : int) : string {
    if (unit.toks[t].len == 0) {
        return ""
    }
    let span = c_span(unit, t)
    return build_string() $(var out) {
        for (i in range(span.len)) {
            out |> write_char(int(unsafe(span.data[i])))
        }
    }
}

// whether token `t` follows token `t - 1` in one file's bytes with nothing but blanks between them:
// no expansion's (a token no expansion made is spelled in its file, after the one before it), of
// the same buffer, and no directive, skipped group or comment in between
def private follows(unit : CUnit; data : uint8 const?; t : int) : bool {
    let tok = unit.toks[t]
    let prev = unit.toks[t - 1]
    return false if (tok.expanded || tok.buffer != prev.buffer)
    for (i in range(prev.at + prev.len, tok.at)) {
        let b = int(unsafe(data[i]))
        return false if (b != ' ' && b != '\t' && b != '\n' && b != '\r' && b != '\v' && b != '\f')
    }
    return true
}

//! The text of tokens `first` to `last`: the bytes between them as written when the tokens cover
//! them, each read from one file with nothing but blanks between, else their spellings with a blank
//! between each two.
[arch(at="ARCHITECTURE_PARSER.md#c-tokens")]
def c_range_text(unit : CUnit; first, last : int) : string {
    let head = unit.toks[first]
    let data = head.spelled == PpSpelled.source ? pp_buffer_data(unit.pp, head.buffer) : null
    var in_place = head.spelled == PpSpelled.source
    for (t in range(first + 1, last + 1)) {
        in_place = in_place && follows(unit, data, t)
    }
    if (!in_place) {
        return join([for (t in range(first, last + 1)); c_spelling(unit, t)], " ")
    }
    let stop = unit.toks[last].at + unit.toks[last].len
    return build_string() $(var out) {
        for (i in range(head.at, stop)) {
            out |> write_char(int(unsafe(data[i])))
        }
    }
}

//! The name of file `file`.
def c_file_name(unit : CUnit; file : int) : string => unit.pp.names[file]

//! `file:line:col` of token `t`.
def c_where(unit : CUnit; t : int) : string {
    let tok = unit.toks[t]
    return "{c_file_name(unit, tok.file)}:{tok.line}:{tok.col}"
}

//! `file:line:col` of an error at token `t`: `c_where`, the end of input where clang places it (`c_end_where`).
[cold_path]
def c_error_where(unit : CUnit; t : int) : string =>
    t == length(unit.toks) - 1 && unit.toks[t].kind == int(CTok.EOF) ? c_end_where(unit) : c_where(unit, t)

//! `file:line:col` where clang places the end of input: at the main file's last newline when the file ends
//! with one - a `\r\n`'s `\r`, a line splice's newline too - else past its last byte - past trailing blanks, comments and empty lines, unlike the end of the
//! last token, which the EOF token keeps; the line splices before it and a line marker's presumed lines counted.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi"), cold_path]
def c_end_where(unit : CUnit) : string {
    let lx & = unsafe(unit.pp.lx)
    let len = lx.flex.len
    let k = length(lx.splices)
    return end_in_splice(unit) if (k > 0 && lx.splices[k - 1].at == len)
    let ends_line = len > 0 && int(lx.flex.bytes[len - 1]) == '\n'
    let crlf = ends_line && len > 1 && int(lx.flex.bytes[len - 2]) == '\r'
    let at = ends_line ? len - (crlf ? 2 : 1) : len
    var start = at
    while (start > 0 && int(lx.flex.bytes[start - 1]) != '\n') {
        start--
    }
    var line = lx.flex.line - (ends_line ? 1 : 0)
    var col = at - start + 1
    if (k > 0) {
        line += k
        col = lx.splices[k - 1].at >= start ? at - lx.splices[k - 1].at + 1 : col
    }
    return "{c_file_name(unit, unit.pp.state.pname)}:{int(uint(line) + unit.pp.state.line_delta)}:{col}"
}

// `c_end_where` of a main file that ends with a line splice: the place of the splice's newline - its `\r` before a
// `\n` - on the line of its backslash
[cold_path]
def private end_in_splice(unit : CUnit) : string {
    let lx & = unsafe(unit.pp.lx)
    let len = lx.flex.len
    let k = length(lx.splices)
    var start = len
    while (start > 0 && int(lx.flex.bytes[start - 1]) != '\n') {
        start--
    }
    var line_start = start
    for (sp in lx.splices) {
        break if (sp.at >= start)
        line_start = start + sp.orig - sp.at
    }
    for (j in range(k - 1)) {
        line_start = lx.splices[j].at >= start ? lx.splices[j].orig : line_start
    }
    let r = length(lx.removed)
    let crlf = r >= 2 && int(lx.removed[r - 2]) == '\r'
    let newline = lx.splices[k - 1].orig - (crlf ? 2 : 1)
    let line = lx.flex.line + k - 1
    return "{c_file_name(unit, unit.pp.state.pname)}:{int(uint(line) + unit.pp.state.line_delta)}:{newline - line_start + 1}"
}

//! The name of token kind `k` as a message spells it: a punctuator or a keyword's first spelling;
//! any other kind by its number.
def c_kind_name(k : int) : string {
    return to_char(k) if (k > 0 && k < 256)
    let puncts = fixed_array("...", "->", "++", "--", "<<", ">>", "<=", ">=", "==", "!=", "&&", "||", "*=", "/=", "%=", "+=", "-=", "<<=", ">>=", "&=", "^=", "|=")
    return puncts[k - int(CTok.ELLIPSIS)] if (k >= int(CTok.ELLIPSIS) && k <= int(CTok.OR_ASSIGN))
    for (kw in KEYWORDS) {
        return kw._0 if (int(kw._1) == k)
    }
    return "token kind {k}"
}

//! The symbol of `name` in the unit's interner, interned when new.
def c_symbol(var unit : CUnit; name : string) : int => intern_name(unit.pp.lx.flex.syms, name)

//! The text of symbol `sym`.
def c_symbol_text(var unit : CUnit; sym : int) : string => pp_symbol_text(unit.pp.lx, sym)

//! the provider of one file in memory, the bytes of a preprocessed unit: read once, the bytes
//! moved to the lexer
class private TextProvider : PpFileProvider {
    path : string
    bytes : array<uint8>
    def override exists(path : string) : bool => path == self.path
    def override read(path : string; var bytes : array<uint8>) : bool {
        // the preprocessor reads only a path `exists` admits
        delete bytes
        bytes <- self.bytes
        return true
    }
    def override identity(path : string) : string => path
}

//! a fresh preprocessor for the unit, the interner of the last one kept so a symbol keeps its id
def private reset(var unit : CUnit) {
    flex_symbols_detach(unit.pp.lx.flex.syms)
    var syms <- unit.pp.lx.flex.syms
    var file_macro_map <- unit.pp.file_macro_map
    let target_entries = unit.pp.target_entries
    unsafe {
        delete unit.pp
    }
    unit.pp <- Preprocessor()
    unit.pp.lx.flex.syms <- syms
    unit.pp.file_macro_map <- file_macro_map
    unit.pp.target_entries = target_entries
    unit.err = ""
    unit.err_at = -1
    unit.toks |> clear()
    unit.pool |> clear()
    unit.splits |> clear()
}

//! the keyword spellings interned once, so a token's kind is one index by its symbol
def private keywords(var unit : CUnit) {
    var syms <- [for (kw in KEYWORDS); c_symbol(unit, kw._0)]
    unit.kind_of_sym |> clear()
    unit.kind_of_sym |> resize(symbol_count(unit.pp.lx.flex.syms))
    for (sym, kw in syms, KEYWORDS) {
        unit.kind_of_sym[sym] = int(kw._1)
        unit.pp.c_keywords[sym] = true
    }
}

//! Open the unit over `bytes`, the text of a preprocessed translation unit, named `name`: the
//! directive layer reads it, so its line markers place the tokens, and expands no macro.
[arch(at="ARCHITECTURE_PARSER.md#c-tokens")]
def c_tokens_open(var unit : CUnit; var bytes : array<uint8>; name : string) {
    reset(unit)
    var provider = new TextProvider(path = normalized_path(name))
    provider.bytes <- bytes
    let none : array<string>
    pp_start(unit.pp, provider, name, none, none)
    keywords(unit)
}

//! Open the unit over the C source `main` read through `provider`, preprocessed with macro
//! expansion as `pp_expand_start` does it; the unit owns `provider` from then on, and the next open
//! deletes it.
[arch(at="ARCHITECTURE_PARSER.md#c-tokens")]
def c_tokens_expand_open(var unit : CUnit; var provider : PpFileProvider?; main : string; predefines : array<string>;
                         search : array<string>; epoch : int64 = -1l; system_from : int = -1) {
    reset(unit)
    pp_expand_start(unit.pp, provider, main, predefines, search, epoch, system_from)
    keywords(unit)
}

//! the C token kind of the preprocessor's token: EOF for a pp-number that is no constant, UNKNOWN for
//! a pp-token no C token is (`#`, `##`, an OTHER token) - clang's parser refuses it
def private c_kind_of(var unit : CUnit) : int {
    let k = unit.pp.tok.tok.kind
    if (k == int(PpTok.IDENTIFIER)) {
        let sym = unit.pp.tok.tok.sym
        return unit.kind_of_sym[sym] if (sym < length(unit.kind_of_sym) && unit.kind_of_sym[sym] != 0)
        if (sym >= length(unit.kind_of_sym)) {
            unit.kind_of_sym |> resize(max(sym + 1, 2 * length(unit.kind_of_sym)))
        }
        unit.kind_of_sym[sym] = int(CTok.IDENTIFIER)
        return int(CTok.IDENTIFIER)
    } elif (k == int(PpTok.PP_NUMBER)) {
        let span = pp_token_span(unit.pp)
        let num = pp_number_read(span.data, span.len, unit.pp.eval.target.ms_extensions)
        return int(!empty(num.error) || num.size_t || num.too_large ? CTok.EOF : num.floating ? CTok.FLOAT_CONSTANT : CTok.INT_CONSTANT)
    } elif (k == int(PpTok.CHAR_CONSTANT)) {
        return int(CTok.CHAR_CONSTANT)
    } elif (k == int(PpTok.STRING_LITERAL)) {
        return int(CTok.STRING_LITERAL)
    } elif ((k > 0 && k < 256 && k != int(PpTok.HASH)) || (k >= int(PpTok.ELLIPSIS) && k <= int(PpTok.OR_ASSIGN))) {
        return k
    }
    return int(CTok.UNKNOWN)
}

//! the preprocessor's token as a C token of kind `kind`: placed at its presumed line and file, and
//! at the column of the outermost macro name when an expansion made it, and in the file as read
//! when the preprocessor expands macros (a preprocessed unit has only its presumed place); a `scratch` or `symbol`
//! spelling copied into the unit's pool
[arch(at="ARCHITECTURE_PARSER.md#c-tokens")]
def private kept(var unit : CUnit; kind : int) : CToken {
    let out & = unsafe(unit.pp.tok)
    var call = out.call
    var at = out.tok
    if (call >= 0) {
        let calls & = unsafe(unit.pp.expansion.calls)
        while (calls[call].parent >= 0) {
            call = calls[call].parent
        }
        at = calls[call].name
    }
    let as_read = unit.pp.expansion != null
    var tok = CToken(kind = kind, sym = out.tok.sym, spelled = out.spelled, buffer = out.buffer, at = out.at, len = out.len,
                     file = out.pname, line = int(out.pline), col = at.col, read_file = as_read ? unit.pp.files[at.file].name : out.pname,
                     read_line = as_read ? at.line : int(out.pline), expanded = out.call >= 0, at_bol = out.tok.at_bol, call = call,
                     made_by = out.call, copy = out.copy, system_header = pp_system_line(unit.pp, at.file, at.line))
    if (out.spelled == PpSpelled.scratch || out.spelled == PpSpelled.symbol) {
        let span = pp_token_span(unit.pp)
        tok.spelled = PpSpelled.scratch
        tok.at = length(unit.pool)
        unit.pool |> resize(tok.at + span.len)
        for (i in range(span.len)) {
            unit.pool[tok.at + i] = unsafe(span.data[i])
        }
    }
    return tok
}

//! The pragmas the C-IR refuses, by the pragma's first one or two tokens: `comment`, which Dumper A
//! refuses, and `clang attribute`, which clang applies to a declaration's attributes and Dumper C does
//! not, and a `clang __debug` or `clang module` command its entry marks `refused`
//! (`ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-debug`). Every other pragma is passed by: one clang does not know
//! it ignores, and the rest it knows change no Dumper A output (`ARCHITECTURE_PARSER.md#c-tokens`);
//! `pack`, `align=`, `options` and `ms_struct` are no record (the record layout reads `pp.packs`), a
//! loop hint and a floating-point pragma are annotations (`ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-loop-hints`,
//! `ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp`), and
//! `GCC error`, `GCC warning` and `GCC poison` the preprocessor does itself.
// queue row J2: `clang attribute`, which Dumper A converts, stays refused
let REFUSED_PRAGMAS <- fixed_array("comment", "clang attribute")

//! how far the read took each record the preprocessor fills
struct private ReadMarks {
    diags : int
    lexer : int
    pragmas : int
}

//! an error the read met: where the read stood when it met it in the file as read, and its text
struct private Met {
    file : int
    line : int
    col : int
    text : string
}

// the presumed name and line of physical line `line` of file `file`: by the `#line` state of its
// inclusion while it is read, else as its path names it
def private presumed(unit : CUnit; file, line : int) : tuple<name : int; line : int> {
    if (unit.pp.state.file == file) {
        return (name = unit.pp.state.pname, line = int(uint(line) + unit.pp.state.line_delta))
    }
    for (k in range(length(unit.pp.frames))) {
        let st & = unsafe(unit.pp.frames[length(unit.pp.frames) - 1 - k].state)
        return (name = st.pname, line = int(uint(line) + st.line_delta)) if (st.file == file)
    }
    return (name = unit.pp.files[file].name, line = line)
}

// `what` placed at physical `line`:`col` of file `file`
def private met_at(unit : CUnit; file, line, col : int; what : string) : Met {
    let at = presumed(unit, file, line)
    return Met(file = file, line = line, col = col, text = "{unit.pp.names[at.name]}:{at.line}:{col}: {what}")
}

// whether place `a` of a file comes before place `b` of the same file: the earlier line and column
def private before(a, b : Met) : bool => a.line < b.line || (a.line == b.line && a.col < b.col)

// the places that lead the read to error `m`: from the file read first, each `#include` that entered
// the next file on the way (its last entry), then `m` itself
def private reading_path(unit : CUnit; m : Met) : array<Met> {
    var path : array<Met>
    path |> push(m)
    var file = m.file
    var found = true
    while (found) {
        found = false
        for (k in range(length(unit.pp.inclusions))) {
            let inc & = unsafe(unit.pp.inclusions[length(unit.pp.inclusions) - 1 - k])
            if (inc.file == file && inc.skip == PpIncludeSkip.none && inc.from != file) {
                path |> push(Met(file = inc.from, line = inc.line, col = inc.col))
                file = inc.from
                found = true
                break
            }
        }
    }
    reverse(path)
    return <- path
}

// whether the read met error `m` before error `best`: of one file, the earlier place; of two, the
// one the read reaches first through the files it includes; of two it cannot order, the one
// recorded first
def private met_first(unit : CUnit; m, best : Met) : bool {
    return before(m, best) if (m.file == best.file)
    return false if (m.file < 0 || best.file < 0)
    let a <- reading_path(unit, m)
    let b <- reading_path(unit, best)
    return false if (a[0].file != b[0].file)
    for (x, y in a, b) {
        return before(x, y) if (x.file != y.file || x.line != y.line || x.col != y.col)
    }
    return length(a) < length(b)
}

// `m` in `best` when the read met it first
def private earliest(unit : CUnit; var best : Met; m : Met) {
    if (empty(best.text) || met_first(unit, m, best)) {
        best = m
    }
}

// why pragma `pr` is refused (`REFUSED_PRAGMAS`, matched by its first tokens), "" when the C-IR passes it by
def private pragma_refusal(pr : PpPragma) : string {
    return "" if (pr.ident)
    return "the pragma '#pragma {pr.text}' is not parsed" if (pr.refused)
    for (refused in REFUSED_PRAGMAS) {
        return "the pragma '#pragma {pr.text}' is not parsed" if (pr.head == refused || pr.head2 == refused)
    }
    return ""
}

//! the first error the read met past `marks`, into `unit.err`: the preprocessor's (a warning is
//! none) where the read stood when it raised it, the lexer's of a token consumed (`done`: every
//! one, the read over) that clang diagnoses - none in a skipped group or of a directive's line -,
//! a pragma's the C-IR refuses
[arch(at="ARCHITECTURE_PARSER.md#c-tokens")]
def private diagnosed(var unit : CUnit; var marks : ReadMarks&; done : bool) : bool {
    var best : Met
    for (k in range(marks.diags, length(unit.pp.diags))) {
        let d & = unsafe(unit.pp.diags[k])
        continue if (d.severity == PpSeverity.warning)
        if (d.line == 0) {
            earliest(unit, best, Met(file = -1, text = d.what))
        } else {
            earliest(unit, best, Met(file = d.raised.file, line = d.raised.line, col = d.raised.col,
                                     text = "{unit.pp.names[d.pname]}:{int(d.pline)}:{d.col}: {d.what}"))
        }
    }
    let consumed = done ? length(unit.pp.lx.diags) : unit.pp.lexer_diags_seen
    for (k in range(marks.lexer, consumed)) {
        let d & = unsafe(unit.pp.lx.diags[k])
        continue if (d.skipped || d.directive || d.literal || d.warning)
        if (d.pline != 0u) {
            earliest(unit, best, Met(file = d.file, line = d.line, col = d.col, text = "{unit.pp.names[d.pname]}:{int(d.pline)}:{d.col}: {d.what}"))
        } else {
            earliest(unit, best, met_at(unit, d.file, d.line, d.col, d.what))
        }
    }
    for (k in range(marks.pragmas, length(unit.pp.pragmas))) {
        let pr & = unsafe(unit.pp.pragmas[k])
        let why = pragma_refusal(pr)
        if (!empty(why)) {
            earliest(unit, best, Met(file = pr.file, line = pr.line, col = pr.col, text = "{unit.pp.names[pr.pname]}:{int(pr.pline)}:{pr.col}: {why}"))
        }
    }
    marks = ReadMarks(diags = length(unit.pp.diags), lexer = max(marks.lexer, consumed), pragmas = length(unit.pp.pragmas))
    unit.err = best.text
    return !empty(unit.err)
}

// clang's compile error for the prefixed literal just handed out when a byte of it starts no UTF-8
// character, "" when none does: at that byte where the literal is spelled in the file read - the
// source's or an argument's token -, else (a macro body's, a pasted one) at clang's file location
// (`spelled_error`)
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags")]
def private literal_encoding_error(var unit : CUnit) : string {
    let pk = unit.pp.tok.tok.kind
    return "" if (pk != int(PpTok.STRING_LITERAL) && pk != int(PpTok.CHAR_CONSTANT))
    let span = pp_token_span(unit.pp)
    let first = int(unsafe(span.data[0]))
    return "" if ((first != 'L' && first != 'u' && first != 'U') || pp_valid_utf8(span.data, span.len))
    let spelled = unit.pp.tok.tok
    for (d in unit.pp.lx.diags) {
        if (d.literal && !d.directive && d.file == spelled.file && d.offset >= spelled.offset && d.offset < spelled.offset + spelled.len) {
            return "{unit.pp.names[d.pname]}:{int(d.pline)}:{d.col}: {d.what}" if (d.pline != 0u)
            return met_at(unit, d.file, d.line, d.col, d.what).text
        }
    }
    return spelled_error(unit, 0, "illegal character encoding in {pk == int(PpTok.STRING_LITERAL) ? "string" : "character"} literal")
}

// clang's compile error for the escapes of the character constant or string literal just handed out
// (`pp_literal_error`), "" when none: at its byte where the literal is spelled in the file read - the
// source's or an argument's token -, else at clang's file location (`spelled_error`)
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags")]
def private literal_escape_error(var unit : CUnit) : string {
    let pk = unit.pp.tok.tok.kind
    return "" if (pk != int(PpTok.STRING_LITERAL) && pk != int(PpTok.CHAR_CONSTANT))
    let span = pp_token_span(unit.pp)
    let width = unit.pp.eval.target.wchar_width > 0 ? unit.pp.eval.target.wchar_width : 32
    let found = pp_literal_error(span.data, span.len, width >= 64 ? 0xFFFFFFFFFFFFFFFFul : (1ul << uint64(width)) - 1ul)
    return "" if (empty(found.what))
    return spelled_error(unit, found.at, found.what)
}

// error `what` of the token just handed out, `shift` bytes into its spelling: where clang's file
// location puts it (`pp_diag_place`) - there where the token is spelled in the file read, the
// source's or an argument's token, else at the use of the macro whose body wrote it
[arch(at="ARCHITECTURE_EXPAND.md#pp-places")]
def private spelled_error(unit : CUnit; shift : int; what : string) : string {
    let d = pp_diag_place(unit.pp, unit.pp.tok)
    return "{unit.pp.names[d.pname]}:{int(d.pline)}:{d.col}: {what}" if (d.spelling.line != 0)
    return met_at(unit, d.file, d.line, d.col + shift, what).text
}

// clang's compile error for the pp-number just handed out (`pp_number_read`): its own error at its
// byte, the `z` suffix's or a value past 64 bits at the number
[arch(at="ARCHITECTURE_PARSER.md#c-tokens")]
def private number_error(var unit : CUnit) : string {
    let span = pp_token_span(unit.pp)
    let num = pp_number_read(span.data, span.len, unit.pp.eval.target.ms_extensions)
    return spelled_error(unit, num.at, num.error) if (!empty(num.error))
    return spelled_error(unit, 0, "'size_t' suffix for literals is a C++23 feature") if (num.size_t)
    return spelled_error(unit, 0, "integer literal is too large to be represented in any integer type")
}

//! `file:line:col` where clang's `getLocForEndOfToken` puts the end of a token that is the last one
//! macro call `call` (a token's `made_by`) made: past the end of that call's expansion in the file -
//! the `)` of the call, or of the first call up its `parent` links whose `)` lies in the file, or past
//! the name of an object-like macro whose name ends it.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags")]
def c_expansion_end(unit : CUnit; call : int) : string {
    let calls & = unsafe(unit.pp.expansion.calls)
    var at = call
    while (calls[at].parent >= 0) {
        let up = calls[at].parent
        break if (calls[up].end_line != calls[at].end_line || calls[up].end_col != calls[at].end_col)
        at = up
    }
    let c & = unsafe(calls[at])
    let named = c.end_line == c.name.line && c.end_col == c.name.col
    return "{c_file_name(unit, c.pname)}:{int(c.end_pline)}:{c.end_col + (named ? c.name.len : 1)}"
}

//! `file:line:col` where clang places a token missing before token `t`: at the end of the token
//! before it - past the line splices inside it -, the end of the expansion that token ends (`c_expansion_end`), or `t`'s own place when
//! the outermost expansion that made the token before made `t` too
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags"), cold_path]
def c_missing_place(unit : CUnit; t : int) : string {
    let last = unit.toks[t - 1]
    let spliced = last.call < 0 && last.spelled == PpSpelled.source ? pp_spliced_end(unit.pp, last.buffer, last.at, last.len) : int2(0, 0)
    return (spliced.x > 0 ? "{c_file_name(unit, last.file)}:{last.line + spliced.x}:{spliced.y}"
        : last.call < 0 ? "{c_file_name(unit, last.file)}:{last.line}:{last.col + last.len}"
        : unit.toks[t].call == last.call ? c_where(unit, t) : c_expansion_end(unit, last.made_by))
}

//! The index in the unit's tokens of the preprocessor's token `emitted` (its count of the tokens
//! before it, as a pragma's `emitted` gives it): past one more for each `::` split before it and
//! each annotation token before it.
def c_token_index(unit : CUnit; emitted : int) : int {
    var at = emitted
    for (k in unit.splits) {
        at += k < emitted ? 1 : 0
    }
    for (k in unit.annots) {
        at += k < emitted ? 1 : 0
    }
    return at
}

// the annotation tokens of the pack and STDC ledger entries past cursors `packs` and `pragmas`
// whose place is before the preprocessor's token `upto`, in the order they were read, each taking
// its place from its pragma and its macro call from `next`, the token after it
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-annotations")]
def private annotations(var unit : CUnit; var packs, pragmas : int&; upto : int; next : CToken) {
    while (true) {
        while (packs < length(unit.pp.packs) && unit.pp.packs[packs].action == PpPackAction.ignored) {
            packs++
        }
        while (pragmas < length(unit.pp.pragmas) && unit.pp.pragmas[pragmas].scoped_col == 0 && empty(unit.pp.pragmas[pragmas].hint)) {
            pragmas++
        }
        let pk = packs < length(unit.pp.packs) && unit.pp.packs[packs].emitted < upto
        let pr = pragmas < length(unit.pp.pragmas) && unit.pp.pragmas[pragmas].emitted < upto
        break if (!pk && !pr)
        let pack_first = pk && (!pr || unit.pp.packs[packs].emitted < unit.pp.pragmas[pragmas].emitted
            || (unit.pp.packs[packs].emitted == unit.pp.pragmas[pragmas].emitted && unit.pp.packs[packs].line < unit.pp.pragmas[pragmas].line))
        var tok = CToken(kind = int(CTok.UNKNOWN), sym = -1, spelled = PpSpelled.scratch, at = length(unit.pool), expanded = next.expanded,
                         call = next.call, made_by = next.made_by)
        if (pack_first) {
            let e & = unsafe(unit.pp.packs[packs])
            tok.file = e.pname
            tok.line = int(e.pline)
            tok.col = e.annot_col
            tok.read_file = unit.pp.files[e.file].name
            tok.read_line = e.line
            tok.annot = e.align ? CAnnot.align : e.action == PpPackAction.ms_struct ? CAnnot.ms_struct : CAnnot.pack
            unit.annots |> push(e.emitted)
            packs++
        } else {
            let e & = unsafe(unit.pp.pragmas[pragmas])
            tok.file = e.pname
            tok.line = int(e.pline)
            tok.col = empty(e.hint) ? e.scoped_col : e.hint_col
            tok.read_file = unit.pp.files[e.file].name
            tok.read_line = e.line
            tok.annot = empty(e.hint) ? CAnnot.fp : CAnnot.loop
            tok.annot_pragma = pragmas
            unit.annots |> push(e.emitted)
            pragmas++
            unit.toks |> push(tok)
            hint_counts(unit, e.hint_first, e.hint_count, e.emitted, tok)
            continue
        }
        unit.toks |> push(tok)
    }
}

// the tokens of each count among loop options `first` to `first + count` that clang's parser reads as
// an expression (`PpLoopOption.expr_first`), each run ended by a `hint_end` annotation at the place
// the preprocessor gave its end; `emitted` the annotation's place in the preprocessor's tokens
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-loop-hints")]
def private hint_counts(var unit : CUnit; first, count, emitted : int; annot : CToken) {
    let held = unit.pp.tok
    for (j in range(first, first + count)) {
        let o = unit.pp.loop_options[j]
        continue if (o.expr_first < 0)
        unit.annots |> reserve(length(unit.annots) + o.expr_count + 1)
        unit.toks |> reserve(length(unit.toks) + o.expr_count + 1)
        for (k in range(o.expr_first, o.expr_first + o.expr_count)) {
            unit.pp.tok = unit.pp.hint_tokens[k]
            let kind = c_kind_of(unit)
            if (kind == int(CTok.EOF) && empty(unit.err)) {
                unit.err = number_error(unit)
                unit.err_at = length(unit.toks)
            }
            unit.annots |> push(emitted)
            unit.toks |> push(kept(unit, kind == int(CTok.EOF) ? int(CTok.UNKNOWN) : kind))
        }
        let end = unit.pp.hint_tokens[o.expr_first + o.expr_count]
        unit.annots |> push(emitted)
        unit.toks |> push(CToken(kind = int(CTok.UNKNOWN), sym = -1, spelled = PpSpelled.scratch, at = length(unit.pool), file = end.pname,
                                 line = int(end.pline), col = end.tok.col, read_file = unit.pp.files[end.tok.file].name, read_line = end.tok.line,
                                 expanded = annot.expanded, call = annot.call, made_by = annot.made_by, annot = CAnnot.hint_end))
    }
    unit.pp.tok = held
}

//! Read the unit's tokens to its end, as the preprocessor hands them out: identifiers become
//! keywords by their symbol, pp-numbers integer or floating constants. False after the first
//! error, the preprocessor's or a token's, which `unit.err` holds with its place; the tokens end
//! with EOF either way.
[arch(at="ARCHITECTURE_PARSER.md#c-tokens")]
def c_tokens_read(var unit : CUnit) : bool {
    var marks : ReadMarks
    var packs = 0
    var pragmas = 0
    while (true) {
        let more = pp_next_token(unit.pp)
        break if (diagnosed(unit, marks, !more) || !more)
        let pk = unit.pp.tok.tok.kind
        if (pk == int(PpTok.OTHER)) {
            let span = pp_token_span(unit.pp)
            continue if (pp_unicode_space_token(span.data, span.len))
        }
        let kind = c_kind_of(unit)
        if (pk == int(PpTok.COLONCOLON)) {
            var colon = kept(unit, int(CTok.COLON))
            annotations(unit, packs, pragmas, unit.pp.emitted, colon)
            colon.len = 1
            unit.splits |> push(unit.pp.emitted - 1)
            unit.toks |> push(colon) // nolint:STYLE012 - the colons append to the unit's tokens
            unit.toks |> push(CToken(kind = colon.kind, sym = -1, spelled = colon.spelled, buffer = colon.buffer, at = colon.at + 1, len = 1,
                                     read_file = colon.read_file, read_line = colon.read_line, expanded = colon.expanded, call = colon.call, copy = colon.copy,
                                     made_by = colon.made_by, file = colon.file, line = colon.line, col = colon.expanded ? colon.col : colon.col + 1,
                                     system_header = colon.system_header))
            continue
        } elif (kind == int(CTok.EOF)) {
            unit.err = number_error(unit)
            break
        }
        var tok = kept(unit, kind)
        if (kind == int(CTok.UNKNOWN)) {
            let d = pp_diag_place(unit.pp, unit.pp.tok)
            tok.file = d.pname
            tok.line = int(d.pline)
            tok.col = d.col
        }
        unit.err = literal_encoding_error(unit)
        if (empty(unit.err)) {
            unit.err = literal_escape_error(unit)
        }
        break if (!empty(unit.err))
        annotations(unit, packs, pragmas, unit.pp.emitted, tok)
        break if (!empty(unit.err))
        unit.toks |> push(tok)
    }
    if (empty(unit.err)) {
        annotations(unit, packs, pragmas, unit.pp.emitted + 1, CToken())
    }
    var end = CToken(kind = int(CTok.EOF), sym = -1, file = 0, line = 1, col = 1, read_line = 1)
    if (!empty(unit.toks)) {
        let last = unit.toks[length(unit.toks) - 1]
        end.file = last.file
        end.line = last.line
        end.read_file = last.read_file
        end.read_line = last.read_line
        end.col = last.col + last.len
        if (last.expanded) {
            // after the call's `)`, the last token the main file's lexer read
            end.file = unit.pp.state.pname
            end.line = int(uint(unit.pp.lx.tok.line) + unit.pp.state.line_delta)
            end.col = unit.pp.lx.tok.col + unit.pp.lx.tok.len
            end.read_file = unit.pp.files[unit.pp.lx.file].name
            end.read_line = unit.pp.lx.tok.line
        }
    }
    unit.toks |> push(end)
    return empty(unit.err)
}

//! `c_tokens_open` and `c_tokens_read` over the bytes of `text`, copied once; `ms_extensions` reads
//! it as the msvc dialect does: its numbers with the Microsoft suffixes clang takes for its MSVC
//! targets, its `wchar_t` 16-bit and unsigned.
def c_tokens_of_text(var unit : CUnit; text : string; name : string; ms_extensions : bool = false) : bool {
    var bytes : array<uint8>
    bytes |> reserve(length(text) + 1)
    peek_data(text) $(chars) {
        for (c in chars) {
            bytes |> push(c)
        }
    }
    c_tokens_open(unit, bytes, name)
    unit.pp.eval.target.ms_extensions = ms_extensions
    if (ms_extensions) {
        unit.pp.eval.target.wchar_width = 16
        unit.pp.eval.target.wchar_unsigned = true
    }
    return c_tokens_read(unit)
}

//! the feature tables read so far, by path: each read once, every unit given a copy
var private feature_tables : table<string; PpFeatures>

//! `c_tokens_expand_open` and `c_tokens_read`, the `#if` feature queries answered by the table
//! `features_path` (`read_features`, read once a path; "" for none, every query 0); a table that
//! cannot be read is the unit's error.
def c_tokens_expand(var unit : CUnit; var provider : PpFileProvider?; main : string; predefines : array<string>;
                    search : array<string>; epoch : int64 = -1l; features_path : string = ""; system_from : int = -1) : bool {
    c_tokens_expand_open(unit, provider, main, predefines, search, epoch, system_from)
    var error : string
    if (!empty(features_path) && !key_exists(feature_tables, features_path)) {
        var read <- read_features(features_path, error)
        if (empty(error)) {
            feature_tables |> emplace(features_path, read)
        }
    }
    if (!empty(features_path) && empty(error)) {
        unit.pp.eval.features := feature_tables[features_path]
    }
    let clean = c_tokens_read(unit)
    if (!empty(error)) {
        unit.err = error
    }
    return clean && empty(error)
}
