options gen2
options indenting = 4

module pp_directives public

require strings
require daslib/strings_boost
require daslib/fio
require pp_lexer public
require pp_eval public
require c_defines

//! Where the preprocessor reads a file: `exists` answers whether `path` names a readable file,
//! `read` fills `bytes` with it and one byte of spare capacity, as `pp_open` wants, and
//! `identity` names the file `path` reaches, the same for every path that reaches it.
class PpFileProvider {
    def abstract exists(path : string) : bool
    def abstract read(path : string; var bytes : array<uint8>) : bool
    def abstract identity(path : string) : string
    def device(path : string) : bool => false
}

//! The provider of the file system, read through `fio`: a file's identity is its real path, every
//! link and `..` resolved by the file system.
[arch(at="ARCHITECTURE_PP.md#pp-files")]
class PpFioProvider : PpFileProvider {
    def override exists(path : string) : bool => stat(path).is_reg
    def override read(path : string; var bytes : array<uint8>) : bool => pp_read_file(path, bytes)
    def override identity(path : string) : string => get_full_file_name(path)
    def override device(path : string) : bool {
        let st = stat(path)
        return st.is_valid && !st.is_reg && !st.is_dir
    }
}

//! A provider over texts in memory, a path each: `add` sets one, `link` makes a folder path stand
//! for another, as a symbolic link does, before the files under it are added.
[arch(at="ARCHITECTURE_PP.md#pp-files")]
class PpMemoryProvider : PpFileProvider {
    files : table<string; string>
    links : table<string; string>
    def add(path, text : string) {
        files |> insert(identity(path), text)
    }
    def link(path, target : string) {
        links |> insert(path, target)
    }
    def override exists(path : string) : bool => key_exists(files, identity(path))
    def override identity(path : string) : string {
        var parts : array<string>
        if (starts_with(path, "/")) {
            parts |> push("")
        }
        for (part in split(path, "/")) {
            if (empty(part) || part == ".") {
                continue
            } elif (part == ".." && !empty(parts) && parts[length(parts) - 1] != ".." && !empty(parts[length(parts) - 1])) {
                parts |> pop()
            } else {
                parts |> push(part)
                let target = links?[join(parts, "/")] ?? ""
                if (!empty(target)) {
                    delete parts
                    parts <- split(identity(target), "/")
                }
            }
        }
        return join(parts, "/")
    }
    def override read(path : string; var bytes : array<uint8>) : bool {
        let key = identity(path)
        return false if (!key_exists(files, key))
        let text = files?[key] ?? ""
        bytes |> reserve(length(text) + 1)
        peek_data(text) $(chars) {
            for (c in chars) {
                bytes |> push(c)
            }
        }
        return true
    }
}

//! How bad a directive's diagnostic is; only a fatal one stops the preprocessor.
enum PpSeverity {
    warning
    error
    fatal
}

//! A diagnostic of the directive layer, at a token's physical place and its presumed one (`#line`).
[arch(at="ARCHITECTURE_PP.md#pp-diags")]
struct PpDiagnostic {
    severity : PpSeverity
    file : int
    offset : int
    line : int
    col : int
    pname : int     //!< the presumed file name, an index of `Preprocessor.names`
    pline : uint
    what : string
    undecided : bool    //!< raised in a group an undecided conditional chose, or at a macro name of a condition PP.2 alone reads
    raised : PpPlace    //!< where the reader stood when it raised it (`pp_reader_place`): past the place for a call or a conditional the end left open
    spelling : PpPlace  //!< where a macro's body wrote the token at fault when the diagnostic stands at the macro's use; line 0 for none
    compile : bool      //!< clang's compile raises it and its `-E` does not
}

//! A token kept past its lexer: its spelling is `len` bytes at `at` of the owner's text pool.
struct PpHeld {
    kind : int
    sym : int
    file : int
    offset : int
    line : int
    col : int
    at : int
    len : int
    has_space : bool
    spelling : PpPlace  //!< where a macro's body wrote it when it stands at the macro's use, as a diagnostic's `spelling`; line 0 for none
    expanded_defined : bool  //!< a condition's `defined` an object-like macro's body or a macro argument produced
}

//! One `#define`: the body is `count` tokens of `Preprocessor.macro_body` from `first`; a
//! variadic macro's last parameter is `__VA_ARGS__`, or the name a GNU `name...` gives it. The
//! line from the name to its last token is bytes `at .. stop` of the working buffer `buffer`.
struct PpMacro {
    name : int
    function_like : bool
    variadic : bool
    params : array<int>
    first : int
    count : int
    file : int
    line : int
    col : int
    undecided : bool    //!< defined in a group an undecided conditional chose
    buffer : int
    at : int
    stop : int
}

//! Why an `#include` read no file.
enum PpIncludeSkip {
    none
    pragma_once         //!< the file said `#pragma once` and was read before
    guard               //!< the file's include guard is defined
    not_found
    too_deep
    needs_expansion     //!< the name is not a header name: PP.3 expands it
}

//! One `#include` met in an active group, read or not.
struct PpInclusion {
    file : int          //!< the file read or skipped, -1 when none was found
    spelled : string    //!< the header name as written, `<...>` or `"..."`
    from : int
    line : int
    col : int
    skip : PpIncludeSkip
}

//! A `#pragma`, or an `#ident` (`ident`), kept for the C-IR ledger, after `emitted` tokens of the
//! translation unit.
struct PpPragma {
    file : int
    line : int
    col : int
    pname : int
    pline : uint
    emitted : int
    ident : bool        //!< an `#ident` or `#sccs` line, `text` its string literal
    text : string       //!< the tokens after `pragma`, a blank where the source had space
    head : string       //!< its first token's spelling, a name's as it reads past splices
    head2 : string      //!< its first two tokens' spellings, a blank between; `head` alone when it has one
    unprinted : bool    //!< a `_Pragma`'s that the operands of a pragma clang's -E prints unexpanded expand to: -E prints no line of it
    scoped_col : int    //!< a well-formed `STDC` switch or `FENV_ROUND`, which clang's parser takes only at file scope or a compound statement's start: the column its error names; 0 for any other
    refused : bool      //!< a `clang __debug` or `clang module` command Dumper A refuses (`clang_debug`, `clang_module`)
    hint : string       //!< a well-formed loop hint: its name as clang's placement error names it (`clang loop`, `unroll`, `nounroll`, `unroll_and_jam`, `nounroll_and_jam`); "" for any other
    hint_col : int      //!< a loop hint's annotation column: the `#`'s, a `_Pragma`'s
    hint_first : int    //!< a loop hint's options: `pp.loop_options` from `hint_first`, `hint_count` of them
    hint_count : int
    hint_error : string //!< the error clang's parser gives the hint's operands where it takes the hint: an argument no option takes, a count out of range
    hint_error_col : int
    fp : PpFpPragma     //!< a well-formed `STDC` switch, `FENV_ROUND`, `clang fp` or `float_control`: the floating-point options it sets
}

//! A floating-point option a pragma leaves (`unset`) or sets to off or on.
enum PpFpSwitch {
    unset
    off
    on
}

//! `contract`'s value (`#pragma clang fp contract`, `STDC FP_CONTRACT`), `unset` when a pragma leaves it.
enum PpFpContract {
    unset
    off
    on
    fast
}

//! `exceptions`'s value (`#pragma clang fp exceptions`, `float_control(except, ...)`), `unset` when a pragma leaves it.
enum PpFpExceptions {
    unset
    ignore
    maytrap
    strict
}

//! `eval_method`'s value (`#pragma clang fp eval_method`), `unset` when a pragma leaves it.
enum PpFpEval {
    unset
    source
    as_double
    extended
}

//! `#pragma STDC FENV_ROUND`'s mode, `unset` when a pragma leaves it.
enum PpFpRound {
    unset
    toward_zero
    to_nearest
    upward
    downward
    to_nearest_from_zero
    dynamic
}

//! What `#pragma float_control` does: nothing (another pragma), set `precise` or `except` to `control_on`, push, pop.
enum PpFloatControl {
    none
    precise
    except
    push
    pop
}

//! The floating-point options one well-formed pragma sets, as clang's handler hands them to its parser
//! (`ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp`): every one it leaves `unset`. A `STDC` switch's `DEFAULT`
//! is C's default, `FP_CONTRACT` on, the others off.
struct PpFpPragma {
    contract : PpFpContract
    reassociate : PpFpSwitch
    reciprocal : PpFpSwitch
    exceptions : PpFpExceptions
    eval_method : PpFpEval
    fenv_access : PpFpSwitch
    cx_limited_range : PpFpSwitch
    round : PpFpRound
    control : PpFloatControl
    control_on : bool   //!< `float_control(precise|except, on)`, or with no value
    control_push : bool //!< `float_control(precise|except, on|off, push)`: the options pushed first
}

//! One option of a loop hint, as clang's compatibility check reads it: its category, a state or a
//! numeric one, a state's `disable`, how clang's error names it and the column it places it at.
struct PpLoopOption {
    category : string
    numeric : bool
    disable : bool
    shown : string
    col : int
    expr_first : int = -1   //!< a count clang's parser reads as a constant expression: its tokens in `pp.hint_tokens` from `expr_first`, `expr_count` of them, then the place of the end clang's parser meets after them; -1 for a state or an integer literal
    expr_count : int
    expr_text : string      //!< such a count's tokens, as clang's errors print the expression
    allow_zero : bool       //!< such a count may be 0: `unroll`, `GCC unroll`, `unroll_and_jam`
    by_value : bool         //!< `#pragma unroll` or `unroll_and_jam` with such a count: 0 or 1 make it a `disable`, as a literal count does
}

//! What a `#pragma pack` does.
enum PpPackAction {
    set
    reset
    push
    pop
    show
    ignored     //!< a malformed one: clang's -E prints its line, its compile ignores it
    ms_struct   //!< a `#pragma ms_struct` that acts: the alignment kept, `ms_on` set
}

//! One `#pragma pack`, after `emitted` tokens: its action, the alignment and the tag it names
//! (0 and "" when none), and the alignment in force after it (0: the target's default).
struct PpPack {
    file : int
    line : int
    col : int
    emitted : int
    action : PpPackAction
    value : int
    tag : string
    current : int
    unprinted : bool    //!< a `_Pragma`'s that the operands of a pragma clang's -E prints unexpanded expand to: -E prints no line of it
    pname : int         //!< with `pline` and `annot_col`, the presumed place of the annotation clang's preprocessor hands its parser: the word `pack`'s, a `_Pragma`'s own
    pline : uint
    annot_col : int
    align : bool        //!< a `#pragma align=` one: its push sets `value` even when it is 0 (natural), and its annotation is `align`'s
    ms_on : bool        //!< whether `#pragma ms_struct on` is in force after it
}

//! A file the preprocessor opened, known by its provider's `identity`: `path` and `name` are those
//! of its first inclusion.
struct PpFile {
    path : string
    identity : string
    name : int
    once : bool         //!< it said `#pragma once`, or an `#import` named it
    guard : int         //!< the macro of its whole-file include guard, -1 when it has none
    entered : int
    system_lines : array<int>   //!< its latest inclusion's system-header switches: from the first line a system header's, from the second not, and so on
}

//! Where a handed-out token's spelling lies.
enum PpSpelled {
    source      //!< `len` bytes at `at` of the file buffer `buffer` (`pp_buffer_data`), past translation phase 2
    body        //!< `len` bytes at `at` of `Preprocessor.macro_text`, a macro body's token
    symbol      //!< the text of the identifier's symbol `tok.sym`
    scratch     //!< `len` bytes at `at` of the expansion's `text` pool: a pasted or stringified token, or a copy
}

//! A token of the translation unit: `tok` placed where it was spelled (a macro body's token in its
//! `#define`), `pline` and `pname` the line and file name `#line` makes it report - for a token of an
//! expansion, the place of the outermost macro name; `call` the macro call it came from, an index of
//! the expansion's `calls`, -1 for a token of the source. `spelled`, `buffer`, `at` and `len` say
//! where its spelling lies (`pp_span_of`). `painted` marks a name read while its macro was
//! disabled: it never expands again. `copy` is the latest argument copy it is in, an index of
//! the expansion's `copies`, 0 for none. `made` marks a token a `#` or a `##` made.
struct PpOutToken {
    tok : PpToken
    pline : uint
    pname : int
    call : int
    spelled : PpSpelled
    buffer : int
    at : int
    len : int
    painted : bool
    made : bool
    copy : int
}

//! One `#embed`'s byte list: its working buffer, the offsets of its first number and past its last,
//! and its `#` - clang's place of the `EmbedExpr` it makes - as lines after the directive name's
//! and a column.
struct PpEmbedRun {
    buffer : int
    first : int
    stop : int
    hash_lines : int
    hash_col : int
}

//! One macro call: the macro (an index of `Preprocessor.macros`), its name token's place and the
//! call that token came from (-1: the source), the presumed place of the outermost name, the
//! presumed line of its end (the `)`, or the name of an object-like macro) and that token's
//! physical line and column, and its arguments, `arg_count` entries of the expansion's `call_args`
//! from `first_arg`. `arg_of` is the call whose argument `arg_k` was being macro-expanded when the
//! name was read (-1: none), `outer` the outermost call through `arg_of` and `parent`, itself at
//! the top; `in_line` marks a call of a directive's line, whose tokens no reader gets.
struct PpCall {
    macro : int
    name : PpToken
    parent : int
    pline : uint
    pname : int
    end_pline : uint
    end_line : int
    end_col : int
    first_arg : int
    arg_count : int
    arg_of : int
    arg_k : int
    outer : int
    in_line : bool
}

//! Where an argument's text as written lies.
enum PpArgText {
    empty       //!< no token
    source      //!< `len` bytes at `at` of the file buffer `buffer`, one stretch of the file
    body        //!< the `len` body tokens of `Preprocessor.macro_body` from `at`: the call is written in a `#define`
    pooled      //!< `len` bytes at `at` of the expansion's `arg_text`: the tokens as read, a blank where one has space
}

//! One argument of a call as written: its file and the byte span from its first token's offset to
//! its last token's end, -1 offsets when it is empty or not spelled in one stretch of a file; and
//! where its text lies (`text`, `buffer`, `at`, `len`).
struct PpCallArg {
    file : int
    from : int
    to : int
    text : PpArgText
    buffer : int
    at : int
    len : int
}

//! A token's place in an argument: it is in a copy of argument `k` of call `call`, `outer` is the
//! copy it was in before that substitution (an index of the expansion's `copies`, 0 for none) and
//! `from_call` the call it was handed out under before it (-1: the source), which a call an
//! argument writes (`F(G(b))`'s `G`) is known by once `F`'s replacement takes its tokens.
struct PpArgCopy {
    call : int
    k : int
    outer : int
    from_call : int
}

//! The macro expansion over the directive layer, PP.3's (`pp_expand.das`): `next_token` hands out
//! the next expanded token into `pp.tok`; `expand_line` expands the tokens of `pp.line` in place,
//! leaving the operands of `defined` alone when `condition`; `macro_changed` hears of a `#define`
//! of a name no macro defines and of every `#undef`, before the table changes, and
//! `restore_builtin` gives back a builtin name `pop_macro` restores. It keeps the call
//! record and the pool of the spellings it made, the argument copies (`copies`, entry 0 none), the
//! texts of the arguments no stretch of a file spells (`arg_text`), and the per-macro parameter
//! counts `pp_macro_uses` computes (`uses_at`, an index of `uses` per macro, -1 not yet, -2 being
//! computed), valid while the unit has made `uses_generation` definitions.
class PpExpansion {
    calls : array<PpCall>
    call_args : array<PpCallArg>
    text : array<uint8>
    copies : array<PpArgCopy>
    arg_text : array<uint8>
    uses : array<int>
    uses_at : array<int>
    uses_generation : int
    uses_stack : array<int>             //!< the macros whose counts are being computed, the first asked first
    uses_cyclic : array<bool>           //!< per macro being computed: it lies on a cycle of the macros being computed
    called_def : table<int; int>    //!< per name a body calls: its one definition, -2 when it has two
    def abstract next_token(var pp : Preprocessor) : bool
    def abstract expand_line(var pp : Preprocessor; condition : bool) : void
    def macro_changed(var pp : Preprocessor; name : PpToken; undef : bool) : void {
        pass
    }
    def is_builtin(pp : Preprocessor; sym : int) : bool => false
    def restore_builtin(sym : int) : void {
        pass
    }
    def operands_open(var pp : Preprocessor; from : int) : void {
        pass
    }
    def operands_pull(var pp : Preprocessor) : bool => false
    def operands_pull_raw(var pp : Preprocessor) : bool => false
    def operands_hand_on() : void {
        pass
    }
    def operands_close(var pp : Preprocessor; eod : PpHeld) : void {
        pass
    }
}

//! An open conditional: `active` while its current group is read, `taken` once a group was (or
//! the conditional sits in a skipped group, so none will be), `undecided` once a line of it, with
//! no expansion set, read a macro otherwise than clang (`line_undecided`), so the group read may not
//! be clang's.
struct PpCond {
    active : bool
    taken : bool
    seen_else : bool
    undecided : bool
    file : int
    line : int
    col : int
}

//! where a file stands on the include-guard pattern
enum private GuardState {
    start
    inside
    closed
    none
}

//! the state of the inclusion being read that a nested `#include` suspends: `dir` is its quote
//! directory, `found_at` the include-path folder `#include_next` searches after (-1: none)
struct PpFileState {
    file : int
    dir : string
    found_at : int
    line_delta : uint
    markers : int       //!< the line markers with flag 1 not yet closed by a flag 2
    pname : int
    cond_base : int
    guard : GuardState
    guard_sym : int
    buffer : int        //!< the id of this inclusion's working buffer, an index of `Preprocessor.buffer_data`
}

//! a suspended file: its lexer with the next token, its state, and that token's lexer
//! diagnostics, held out of `lx.diags` until the file resumes
struct PpFrame {
    lx : PpLexer
    state : PpFileState
    pending : bool
    held_diags : array<PpDiag>
    pack_on_entry : int         //!< the pack alignment in force at the `#include`
    include_at : PpDiagnostic   //!< the place of the `#include`'s name, as a diagnostic there has it
}

//! a `#pragma pack(push, ...)` not yet popped: its tag, the alignment it saved and the place of its `pack`
struct PpPackSlot {
    tag : string
    current : int
    pushed : PpDiagnostic
}

enum private PpDirective {
    unknown
    define
    undef
    hash_include
    hash_include_next
    hash_import
    hash_if
    ifdef
    ifndef
    hash_elif
    hash_elifdef
    hash_elifndef
    hash_else
    endif
    line
    error
    warning
    pragma
    ident
    embed
}

//! The nesting of `#include` clang allows: the main file and 199 more.
let PP_MAX_INCLUDE_DEPTH = 200

//! The alignment clang's `#pragma pack(show)` reports while no pack is in force, on every target.
let PP_PACK_SHOWN_DEFAULT = 8

//! The name the predefined macros' buffer reports.
let PP_BUILTIN_NAME = "<built-in>"

//! clang's warning at a `__VA_ARGS__` (`-pedantic`, C99 6.10.3p5) or a `__VA_OPT__` met outside a C99 variadic
//! macro's replacement list, `""` at any other name.
[arch(at="ARCHITECTURE_VA_NAMES.md#pp-va-names")]
def pp_va_name_warning(pp : Preprocessor; sym : int) : string {
    return "" if (pp.va_args_param)
    return "__VA_ARGS__ can only appear in the expansion of a C99 variadic macro" if (sym == pp.sym_va_args)
    return "__VA_OPT__ can only appear in the expansion of a variadic macro" if (sym == pp.sym_va_opt)
    return ""
}

//! The preprocessor over one translation unit: one lexer, the files it suspended for an
//! `#include`, the macro table and the ledgers. Read it with `pp_next_token`; every field is the
//! caller's to read and the preprocessor's to write.
struct Preprocessor {
    provider : PpFileProvider?
    lx : PpLexer
    state : PpFileState
    frames : array<PpFrame>
    pending : bool                      //!< `lx.tok` is the next token, read past a directive's line
    search : array<string>              //!< the include path, in order
    system_from : int                   //!< the first folder of `search` clang searches as a system one (`-isystem`), `length(search)` for none
    files : array<PpFile>
    file_of : table<string; int>
    read_files : array<string>          //!< the identities of the files whose bytes or existence the unit read, once each, in first-touch order: every file opened (`files`), every `#embed` resource and every file the include search or `__has_embed`'s lookup found
    absent_files : array<string>        //!< the full paths the include search or `__has_embed`'s lookup tried and found no file or device at, once each, in first-try order: a file created at one changes what the unit reads
    touched : table<string>             //!< every entry of `read_files` and every path tried absent, as tried
    names : array<string>               //!< the presumed file names: every file's path, every `#line` name
    marker_names : array<int>           //!< per open flag-1 line marker, the presumed name in force before it, the open files' in order
    name_of : table<string; int>        //!< per file's own path, its index of `names`
    written_of : table<string; int>     //!< per name a `#line` or line marker writes, its own index of `names`, kept apart from a file's path of the same text
    tok : PpOutToken                    //!< the token `pp_next_token` read
    emitted : int                       //!< the tokens `pp_next_token` handed out
    marker_emitted : int                //!< `emitted` when clang's `-E` last moved to a new line marker: a file entered or left, a `#line`, a system header switch in a header
    directives_read : int               //!< the directive lines read in active and skipped groups
    conds : array<PpCond>
    macros : array<PpMacro>             //!< every definition in order, an `#undef` leaves it here
    macro_of : table<int; int>          //!< a defined name's index in `macros`
    macro_body : array<PpHeld>
    macro_text : array<uint8>
    line : array<PpHeld>                //!< the tokens of the directive being read
    line_text : array<uint8>
    diags : array<PpDiagnostic>
    pragmas : array<PpPragma>
    packs : array<PpPack>
    pack_stack : array<PpPackSlot>
    pack_now : int
    ms_now : bool                       //!< `#pragma ms_struct on` is in force
    nonnull_on : bool                   //!< `#pragma clang assume_nonnull begin` is in force, at `nonnull_at`
    nonnull_at : PpHeld
    pragma_hash_col : int               //!< the column of the `#` of the `#pragma` line being done
    in_unprinted_operands : bool        //!< the operands of a pragma clang's -E prints unexpanded are being macro-expanded
    print_view : bool                   //!< the stream clang's -E prints is read: a pragma -E prints unexpanded keeps its operands as written
    pulling : bool                      //!< a pragma's operands are read one expanded token at a time, as clang's compile reads them
    inclusions : array<PpInclusion>
    directive_of : table<int; PpDirective>
    fatal : bool                        //!< a fatal diagnostic ended the translation unit
    sym_defined : int
    sym_va_args : int
    sym_va_opt : int
    sym_once : int
    sym_system_header : int
    sym_pack : int
    sym_align : int
    sym_ms_struct : int
    sym_options : int
    sym_push : int
    sym_pop : int
    sym_show : int
    sym_push_macro : int
    sym_pop_macro : int
    loop_options : array<PpLoopOption>  //!< the options of every loop hint, each hint's in a run (`PpPragma.hint_first`)
    hint_tokens : array<PpOutToken>     //!< the tokens of every loop-hint count clang's parser reads as an expression (`PpLoopOption.expr_first`)
    c_keywords : table<int; bool>       //!< the C keywords' symbols, which clang's pragma handlers read as no identifier; the C reader's to fill
    brace_depth : int                   //!< the `{` handed out not yet closed by a `}`
    fp_eval_scopes : array<int>         //!< per `#pragma clang fp eval_method` clang's Sema has acted on and not yet forgotten, the `brace_depth` it stood at
    fp_eval_closing : bool              //!< a `}` was just handed out: the scopes it closes end once the next token is
    section_flags : table<string; int>  //!< `#pragma clang section`'s section names, each with the flags its kind gives it
    clang_sections : array<tuple<emitted : int; kind : string; name : string>> //!< every `kind = "name"` pair of a `#pragma clang section`, in order, at the count of the tokens before it; "" resets the kind
    pushed_macros : table<int; array<int>>  //!< `#pragma push_macro`'s saved definitions of a name, -1 for none, -3 for the builtin the name is
    last_tok : PpToken                  //!< the directive's last token read
    expansion : PpExpansion?            //!< the macro expansion `pp_next_token` hands out through; none: the directive layer's tokens
    buffer_data : array<uint8?>         //!< per buffer id, the first byte of a file's working buffer, valid for the unit's life
    closed : array<array<uint8>>        //!< the working buffers of the closed files, kept so their spellings outlive them
    closed_splices : table<int; array<PpSplice>> //!< per buffer id of a closed file that held a line splice, its splices
    name_scratch : array<uint8>         //!< a `#line` name unescaped, zero-ended, looked up in place
    unexpanded : array<int>             //!< with no expansion set: the tokens handed out before each undecided conditional line and each `#line` line that names a macro, which only PP.3 reads as clang does
    sym_has_include : int
    sym_has_include_next : int
    sym_has_embed : int
    embedded : array<PpOutToken>        //!< the tokens an `#embed` hands out before the line after it, from `embedded_next` on
    embedded_next : int
    embed_runs : array<PpEmbedRun>      //!< each `#embed`'s byte list
    in_macro_args : int                 //!< the macro calls whose arguments are being collected
    layer_tokens : int                  //!< the tokens the directive layer handed out, ahead of `emitted` by what the expansion read ahead
    unexpanded_query : table<int; bool> //!< the queries whose operand clang does not expand (`PP_UNEXPANDED_QUERIES`)
    expanded_builtin : table<int; bool> //!< the builtin names the expansion replaces (`PP_EXPANDED_BUILTINS`)
    eval : PpEval                       //!< the `#if` evaluator: its line, target, feature table (the caller's to set) and last diagnostics
    lexer_diags_seen : int              //!< the entries of `lx.diags` whose token was consumed, and so marked
    poisoned : table<int; bool>         //!< the names `#pragma GCC poison` poisoned: any later use is an error
    reading_raw : bool                  //!< a `#pragma` line is being read: a poisoned name in it is no use the read reports
    pragma_operator : bool              //!< `pp.line` is a `_Pragma` operand's, not a `#pragma` line's: its end is the operator's place
    va_args_param : bool                //!< a C99 variadic macro's replacement list is being read: `__VA_ARGS__` in it is its parameter
    sym_gcc : int
    sym_clang : int
    sym_poison : int
    sym_dependency : int
    sym_diagnostic : int
    sym_stdc : int
    sym_ignored : int
    sym_fatal : int
    diagnostic_pushes : int             //!< the `#pragma clang diagnostic push`es not yet popped
    sym_error : int
    sym_warning : int
    file_macro_map : array<tuple<from : string; to : string>> //!< the caller's names `__FILE__` and `__BASE_FILE__` of a file's own path take another text under, as the native build from the root names them: a folder's prefix (`/`-ended), a file's whole name
    target_entries : int //!< how many of the leading predefined entries `pp_start` takes state the target (the dialect's table), the evaluator's facts read from them alone; the rest (the sidecar's defines) define macros only, as clang takes `-D` for a macro, never for a target fact; 0: every entry
}

def private intern_text(var pp : Preprocessor; text : string) : int => intern_name(pp.lx.flex.syms, text)

//! clang's builtin names the expansion replaces by a value (`Preprocessor::RegisterBuiltinMacros`),
//! which PP.2 alone hands out as names.
let PP_EXPANDED_BUILTINS <- ["__FILE__", "__LINE__", "__COUNTER__", "__DATE__", "__TIME__", "__TIMESTAMP__", "__INCLUDE_LEVEL__", "__FLT_EVAL_METHOD__",
                             "__BASE_FILE__", "__FILE_NAME__", "_Pragma"]

def private name_id(var pp : Preprocessor; name : string) : int {
    let known = pp.name_of?[name] ?? -1
    return known if (known >= 0)
    pp.names |> push(name)
    pp.name_of |> insert(name, length(pp.names) - 1)
    return length(pp.names) - 1
}

def private intern_directives(var pp : Preprocessor) {
    let names <- [("define", PpDirective.define), ("undef", PpDirective.undef), ("include", PpDirective.hash_include),
                  ("include_next", PpDirective.hash_include_next), ("if", PpDirective.hash_if), ("ifdef", PpDirective.ifdef),
                  ("ifndef", PpDirective.ifndef), ("elif", PpDirective.hash_elif), ("elifdef", PpDirective.hash_elifdef),
                  ("elifndef", PpDirective.hash_elifndef), ("else", PpDirective.hash_else), ("endif", PpDirective.endif),
                  ("line", PpDirective.line), ("error", PpDirective.error), ("warning", PpDirective.warning),
                  ("pragma", PpDirective.pragma), ("import", PpDirective.hash_import), ("ident", PpDirective.ident), ("embed", PpDirective.embed),
                  ("sccs", PpDirective.ident)]
    for (entry in names) {
        pp.directive_of |> insert(intern_text(pp, entry._0), entry._1)
    }
    pp.sym_defined = intern_text(pp, "defined")
    pp.sym_va_args = intern_text(pp, "__VA_ARGS__")
    pp.sym_va_opt = intern_text(pp, "__VA_OPT__")
    pp.sym_once = intern_text(pp, "once")
    pp.sym_system_header = intern_text(pp, "system_header")
    pp.sym_pack = intern_text(pp, "pack")
    pp.sym_align = intern_text(pp, "align")
    pp.sym_ms_struct = intern_text(pp, "ms_struct")
    pp.sym_options = intern_text(pp, "options")
    pp.sym_push = intern_text(pp, "push")
    pp.sym_pop = intern_text(pp, "pop")
    pp.sym_show = intern_text(pp, "show")
    pp.sym_push_macro = intern_text(pp, "push_macro")
    pp.sym_pop_macro = intern_text(pp, "pop_macro")
    pp.sym_gcc = intern_text(pp, "GCC")
    pp.sym_clang = intern_text(pp, "clang")
    pp.sym_poison = intern_text(pp, "poison")
    pp.sym_dependency = intern_text(pp, "dependency")
    pp.sym_diagnostic = intern_text(pp, "diagnostic")
    pp.sym_stdc = intern_text(pp, "STDC")
    pp.sym_ignored = intern_text(pp, "ignored")
    pp.sym_fatal = intern_text(pp, "fatal")
    pp.sym_error = intern_text(pp, "error")
    pp.sym_warning = intern_text(pp, "warning")
    pp.sym_has_include = intern_text(pp, "__has_include")
    pp.sym_has_include_next = intern_text(pp, "__has_include_next")
    pp.sym_has_embed = intern_text(pp, "__has_embed")
    for (name in PP_UNEXPANDED_QUERIES) {
        pp.unexpanded_query |> insert(intern_text(pp, name), true)
    }
    for (name in PP_EXPANDED_BUILTINS) {
        pp.expanded_builtin |> insert(intern_text(pp, name), true)
    }
}

//! `path` with its doubled `/` and, unless `keep_dots`, its `.` components removed; a `..` stays,
//! since only the file system knows where it leads past a link
[arch(at="ARCHITECTURE_PP.md#pp-files")]
def normalized_path(path : string; keep_dots : bool = false) : string {
    var parts : array<string>
    for (part in split(path, "/")) {
        continue if ((part == "." && !keep_dots) || (empty(part) && !empty(parts)))
        parts |> push(part)
    }
    return length(parts) == 1 && empty(parts[0]) ? "/" : join(parts, "/")
}

// the file the search names `name` in the folder `dir`: the folder and the name joined, each `.`
// component kept, as clang names it (`src/./inc/x.h` for `#include "./inc/x.h"` from `src`, `src/sub/./h3.h`
// for `#include "h3.h"` from `src/sub/./h2.h`)
def private searched_path(dir, name : string) : string => normalized_path(empty(dir) ? name : path_join(dir, name), true)

// note the file `identity` names in `read_files`
def private note_read(var pp : Preprocessor; identity : string) {
    return if (key_exists(pp.touched, identity))
    pp.touched |> insert(identity)
    pp.read_files |> push(identity)
}

//! whether a file is at `path` (`exists`), as the include search and the `#embed` lookups ask: a
//! file found is noted in `read_files`, a path that holds no file nor device in `absent_files` by its
//! full path
[arch(at="ARCHITECTURE_PP.md#pp-files")]
def private probe_file(var pp : Preprocessor; path : string) : bool {
    if (pp.provider->exists(path)) {
        note_read(pp, pp.provider->identity(path))
        return true
    }
    if (!key_exists(pp.touched, path) && !pp.provider->device(path)) {
        pp.touched |> insert(path)
        let dir = pp.provider->identity(dir_name(path))
        let full = starts_with(dir, "/") ? path_join(dir, base_name(path)) : normalized_path(starts_with(path, "/") ? path : "{getcwd()}/{path}")
        if (full == path || !key_exists(pp.touched, full)) {
            pp.touched |> insert(full)
            pp.absent_files |> push(full)
        }
    }
    return false
}

def private register_file(var pp : Preprocessor; path, identity : string) : int {
    note_read(pp, identity)
    let id = length(pp.files)
    pp.files |> emplace(PpFile(path = path, identity = identity, name = name_id(pp, path), guard = -1))
    pp.file_of |> insert(identity, id)
    return id
}

def private presumed_line(pp : Preprocessor; line : int) : uint => uint(line) + pp.state.line_delta

//! Whether an open conditional is undecided: the group read, and every token, diagnostic and
//! definition in it, may not be clang's.
def pp_in_undecided_group(pp : Preprocessor) : bool {
    for (c in pp.conds) {
        return true if (c.undecided)
    }
    return false
}

//! whether line `line` of file `file`'s latest inclusion is a system header's for clang
[arch(at="ARCHITECTURE_PP_SYSTEM.md#pp-system-headers")]
def pp_system_line(pp : Preprocessor; file, line : int) : bool {
    return false if (file < 0 || file >= length(pp.files))
    var in_header = false
    for (from in pp.files[file].system_lines) {
        break if (line < from)
        in_header = !in_header
    }
    return in_header
}

//! line `line` of the file being read made a system header's (`header`) or a user one's from there on
[arch(at="ARCHITECTURE_PP_SYSTEM.md#pp-system-headers")]
def private system_switch(var pp : Preprocessor; line : int; header : bool) {
    var lines & = unsafe(pp.files[pp.state.file].system_lines)
    while (!empty(lines) && lines[length(lines) - 1] >= line) {
        lines |> pop()
    }
    if (pp_system_line(pp, pp.state.file, line) != header) {
        lines |> push(line)
    }
}

//! The diagnostic `d` kept, unless it is a warning placed at a system header's line, which clang
//! does not show. `in_system`: a warning clang shows in a system header too.
[arch(at="ARCHITECTURE_PP_SYSTEM.md#pp-system-headers")]
def pp_add_diag(var pp : Preprocessor; d : PpDiagnostic; in_system : bool = false) {
    if (d.severity != PpSeverity.warning || in_system || !pp_system_line(pp, d.file, d.line)) {
        pp.diags |> push(d)
    }
}

def private diagnose_at(var pp : Preprocessor; severity : PpSeverity; at : PpToken; what : string; in_system : bool = false) {
    pp_add_diag(pp, PpDiagnostic(severity = severity, file = at.file, offset = at.offset, line = at.line, col = at.col,
                                  pname = pp.state.pname, pline = presumed_line(pp, at.line), what = what,
                                  undecided = pp_in_undecided_group(pp), raised = pp_reader_place(pp.lx)), in_system)
}

def private diagnose_held(var pp : Preprocessor; severity : PpSeverity; at : PpHeld; what : string) {
    pp_add_diag(pp, held_diagnostic(pp, severity, at, what))
}

//! the diagnostic `what` at the held token `at`, as `diagnose_held` raises it, not yet kept
def private held_diagnostic(pp : Preprocessor; severity : PpSeverity; at : PpHeld; what : string) : PpDiagnostic {
    return PpDiagnostic(severity = severity, file = at.file, offset = at.offset, line = at.line, col = at.col,
                        pname = pp.state.pname, pline = presumed_line(pp, at.line), what = what,
                        undecided = pp_in_undecided_group(pp), raised = pp_reader_place(pp.lx), spelling = at.spelling)
}

//! the pack warning `d` of clang's compile, kept as the reader stands now
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private raise_pack_warning(var pp : Preprocessor; d : PpDiagnostic; what : string) {
    return if (pp.print_view)
    var w = d
    w.what = what
    w.compile = true
    w.raised = pp_reader_place(pp.lx)
    pp_add_diag(pp, w)
}

def private diagnose(var pp : Preprocessor; severity : PpSeverity; what : string) {
    diagnose_at(pp, severity, pp.lx.tok, what)
}

//! the definitions of the predefined-macro entries as directive text, the buffer clang reads first
[arch(at="ARCHITECTURE_PP.md#pp-start")]
def private builtin_text(var pp : Preprocessor; predefines : array<string>) : string {
    return build_string() $(var out) {
        var parsed : Define
        for (entry in predefines) {
            if (!parse_define(entry, parsed)) {
                pp.diags |> push(PpDiagnostic(severity = PpSeverity.error, what = "not a macro definition: {entry}"))
                continue
            }
            out |> write("#define {parsed.name}")
            if (parsed.fn_like) {
                out |> write("({join(parsed.params, ",")})")
            }
            out |> write(" {parsed.value}\n")
        }
    }
}

//! read file `id` by `path`, found in the include-path folder `found_at` (-1: none)
[arch(at="ARCHITECTURE_PP.md#pp-search")]
def private open_file(var pp : Preprocessor; id : int; path : string; found_at : int; var bytes : array<uint8>) {
    pp_open(pp.lx, bytes, id, path)
    pp.files[id].entered++
    pp.pending = false
    pp.state = PpFileState(file = id, dir = dir_name(path), found_at = found_at, pname = name_id(pp, path),
                           cond_base = length(pp.conds), guard = GuardState.start, guard_sym = -1, buffer = length(pp.buffer_data))
    pp.buffer_data |> push(pp.lx.flex.data)
}

//! suspend the file being read, with its next token, and open file `id`; the lexer diagnostics of
//! that token, not yet consumed, are held in the frame until the file resumes
[arch(at="ARCHITECTURE_PP.md#pp-diags")]
def private push_file(var pp : Preprocessor; id : int; path : string; found_at : int; var bytes : array<uint8>; include_at : PpDiagnostic = PpDiagnostic()) {
    var frame = PpFrame(lx <- pp.lx, state = pp.state, pending = pp.pending, pack_on_entry = pp.pack_now, include_at = include_at)
    pp.lx.flex.syms <- frame.lx.flex.syms
    pp.lx.diags <- frame.lx.diags
    if (pp.lexer_diags_seen < length(pp.lx.diags)) {
        frame.held_diags |> reserve(length(pp.lx.diags) - pp.lexer_diags_seen)
        for (i in range(pp.lexer_diags_seen, length(pp.lx.diags))) {
            frame.held_diags |> push(pp.lx.diags[i])
        }
        pp.lx.diags |> resize(pp.lexer_diags_seen)
    }
    pp.frames |> emplace(frame)
    pp.marker_emitted = pp.emitted
    open_file(pp, id, path, found_at, bytes)
}

//! close the file being read and resume the one that included it, at the token it stopped on;
//! the interner lets go of the closed file's bytes first, and the bytes move to `pp.closed`
def private pop_file(var pp : Preprocessor) {
    flex_symbols_detach(pp.lx.flex.syms)
    pp.marker_names |> resize(length(pp.marker_names) - pp.state.markers)
    var frame <- pp.frames[length(pp.frames) - 1]
    pp.frames |> pop()
    pp.marker_emitted = pp.emitted
    var syms <- pp.lx.flex.syms
    var diags <- pp.lx.diags
    pp.closed |> emplace(pp.lx.flex.bytes)
    if (!empty(pp.lx.splices)) {
        pp.closed_splices[pp.state.buffer] <- pp.lx.splices
    }
    delete pp.lx.splices
    pp.lx <- frame.lx
    pp.lx.flex.syms <- syms
    pp.lx.diags <- diags
    pp.lx.diags |> push_from(frame.held_diags)
    pp.state = frame.state
    pp.pending = frame.pending
    if (frame.pack_on_entry != pp.pack_now) {
        raise_pack_warning(pp, frame.include_at, "the current #pragma pack alignment value is modified in the included file")
    }
}

//! Start preprocessing `main` read through `provider`: the `predefines` (entries of
//! `parse_define`, `read_predefined`'s table then the sidecar's) are defined before its first
//! line, and `<...>` names are searched in `search`, in order, its folders from `system_from` on
//! system ones (-1: none, `ARCHITECTURE_PP_SYSTEM.md`). False, with a diagnostic, when `main`
//! cannot be read.
[arch(at="ARCHITECTURE_PP.md#pp-start")]
def pp_start(var pp : Preprocessor; var provider : PpFileProvider?; main : string; predefines : array<string>;
             search : array<string>; system_from : int = -1) : bool {
    pp.provider = provider
    pp.search := search
    pp.system_from = system_from >= 0 && system_from < length(search) ? system_from : length(search)
    pp.eval.target = pp_eval_target(predefines, pp.target_entries > 0 ? pp.target_entries : -1)
    intern_directives(pp)
    var bytes : array<uint8>
    let path = normalized_path(main, true)
    if (!provider->exists(path) || !provider->read(path, bytes)) {
        pp.diags |> push(PpDiagnostic(severity = PpSeverity.error, what = "cannot read {main}"))
        return false
    }
    open_file(pp, register_file(pp, path, provider->identity(path)), path, -1, bytes)
    var builtin : array<uint8>
    let text = builtin_text(pp, predefines)
    builtin |> reserve(length(text) + 1)
    peek_data(text) $(chars) {
        for (c in chars) {
            builtin |> push(c)
        }
    }
    let id = length(pp.files)
    pp.files |> emplace(PpFile(path = PP_BUILTIN_NAME, name = name_id(pp, PP_BUILTIN_NAME), guard = -1))
    push_file(pp, id, PP_BUILTIN_NAME, -1, builtin)
    return true
}

def private skipping(pp : Preprocessor) : bool => !empty(pp.conds) && !pp.conds[length(pp.conds) - 1].active

//! the lexer diagnostics raised before entry `upto` marked with the group that takes their token,
//! skipped, read or chosen by an undecided conditional - a token read past a directive's line is
//! consumed after the directive - and placed at their presumed line and file while their file is
//! still the one read
[arch(at="ARCHITECTURE_PP.md#pp-diags")]
def private mark_lexer_diags(var pp : Preprocessor; upto : int) {
    return if (pp.lexer_diags_seen >= upto)
    let skipped = skipping(pp)
    let undecided = pp_in_undecided_group(pp)
    var kept = pp.lexer_diags_seen
    for (i in range(pp.lexer_diags_seen, upto)) {
        continue if (pp.lx.diags[i].warning && pp_system_line(pp, pp.lx.diags[i].file, pp.lx.diags[i].line))
        if (kept != i) {
            pp.lx.diags[kept] = pp.lx.diags[i]
        }
        pp.lx.diags[kept].skipped = skipped && !pp.lx.diags[kept].when_skipped
        pp.lx.diags[kept].undecided = undecided
        pp.lx.diags[kept].pname = pp.state.pname
        pp.lx.diags[kept].pline = presumed_line(pp, pp.lx.diags[kept].line)
        kept++
    }
    if (kept < upto) {
        let total = length(pp.lx.diags)
        for (i in range(upto, total)) {
            pp.lx.diags[kept + i - upto] = pp.lx.diags[i]
        }
        pp.lx.diags |> resize(total - upto + kept)
    }
    pp.lexer_diags_seen = kept
}

//! the current token consumed: its lexer diagnostics marked, and a poisoned name read outside a
//! skipped group and a raw line an error, `__VA_ARGS__` or `__VA_OPT__` read there outside a C99
//! variadic macro's replacement list a warning
[arch(at="ARCHITECTURE_PP.md#pp-poison")]
def private consumed(var pp : Preprocessor) {
    mark_lexer_diags(pp, length(pp.lx.diags))
    return if (pp.lx.tok.kind != int(PpTok.IDENTIFIER) || skipping(pp))
    if (!pp.reading_raw && key_exists(pp.poisoned, pp.lx.tok.sym)) {
        diagnose(pp, PpSeverity.error, "attempt to use a poisoned identifier")
    } elif (!pp.reading_raw) {
        let what = pp_va_name_warning(pp, pp.lx.tok.sym)
        if (!empty(what)) {
            diagnose(pp, PpSeverity.warning, what)
        }
    }
}

//! the lexer diagnostics met past a directive's last token up to its line's end - an unterminated
//! comment opening there - marked while the line is read, before the directive opens or closes a
//! group or moves the presumed place; the pending token's own stay for its consumption
[arch(at="ARCHITECTURE_PP.md#pp-diags")]
def private mark_line_end_diags(var pp : Preprocessor) {
    var upto = pp.lexer_diags_seen
    while (upto < length(pp.lx.diags) && pp.lx.diags[upto].line <= pp.last_tok.line) {
        upto++
    }
    mark_lexer_diags(pp, upto)
}

//! the current token, one of a directive's line, consumed and kept as the line's last: a bad byte
//! in it is marked `directive`
[arch(at="ARCHITECTURE_PP.md#pp-diags")]
def private consumed_on_line(var pp : Preprocessor) {
    for (i in range(pp.lexer_diags_seen, length(pp.lx.diags))) {
        pp.lx.diags[i].directive = !pp.lx.diags[i].on_lines
    }
    consumed(pp)
    pp.last_tok = pp.lx.tok
}

//! Whether `#pragma GCC poison` poisoned the name `sym`.
def pp_poisoned(pp : Preprocessor; sym : int) : bool => key_exists(pp.poisoned, sym)

//! the next raw token: the one a directive read past its line, or the lexer's next; false at the
//! end of the file being read
def private fetch(var pp : Preprocessor) : bool {
    var got = false
    if (pp.pending) {
        pp.pending = false
        got = pp.lx.tok.kind != int(PpTok.EOF)
    } else {
        got = pp_next(pp.lx)
    }
    consumed(pp)
    return got
}

//! the next token of the directive's line; false at its end, the token after it then pending and
//! a lexer diagnostic met on the line before it marked as the line's
def private next_on_line(var pp : Preprocessor) : bool {
    return false if (pp.pending)
    if (!pp_next(pp.lx) || pp.lx.tok.at_bol) {
        pp.pending = true
        mark_line_end_diags(pp)
        return false
    }
    consumed_on_line(pp)
    return true
}

//! skip the rest of the directive's line; the tokens skipped
def private skip_rest(var pp : Preprocessor) : int {
    var n = 0
    while (next_on_line(pp)) {
        n++
    }
    return n
}

def private extra_tokens(var pp : Preprocessor; name : string) {
    if (next_on_line(pp)) {
        diagnose(pp, PpSeverity.warning, "extra tokens at end of #{name} directive")
        skip_rest(pp)
    }
}

//! the current token kept in `held`, its spelling appended to `text`
def private hold(pp : Preprocessor; var held : array<PpHeld>; var text : array<uint8>) {
    let ft & = unsafe(pp.lx.flex.tok)
    let at = length(text)
    text |> resize(at + ft.len)
    for (i in range(ft.len)) {
        text[at + i] = pp.lx.flex.bytes[ft.start + i]
    }
    let t & = unsafe(pp.lx.tok)
    held |> push(PpHeld(kind = t.kind, sym = t.sym, file = t.file, offset = t.offset, line = t.line, col = t.col,
                        at = at, len = ft.len, has_space = t.has_space))
}

//! the rest of the directive's line into `pp.line`, from the current token when `from_current`
def private read_line(var pp : Preprocessor; from_current : bool) {
    pp.line |> clear()
    pp.line_text |> clear()
    if (from_current) {
        hold(pp, pp.line, pp.line_text)
    }
    while (next_on_line(pp)) {
        hold(pp, pp.line, pp.line_text)
    }
}

//! the rest of a `#pragma` line into `pp.line`, read as clang reads it, with no poisoned name
//! reported
[arch(at="ARCHITECTURE_PP.md#pp-poison")]
def private read_raw_line(var pp : Preprocessor) {
    pp.reading_raw = true
    read_line(pp, false)
    pp.reading_raw = false
}

//! The spelling of a held token of `text`.
def held_spelling(h : PpHeld; text : array<uint8>) : string => slice(text, h.at, h.at + h.len)

//! Whether a held token of `text` is spelled `s`.
def held_is(h : PpHeld; text : array<uint8>; s : string) : bool {
    return false if (h.len != length(s))
    var same = true
    peek_data(s) $(chars) {
        for (i in range(h.len)) {
            same = same && text[h.at + i] == chars[i]
        }
    }
    return same
}

//! The tokens `held` of `text` spelled, a blank where the source had space.
def held_text(held : array<PpHeld>; text : array<uint8>) : string {
    return build_string() $(var out) {
        for (h, i in held, count()) {
            if (i > 0 && h.has_space) {
                out |> write(" ")
            }
            out |> write(held_spelling(h, text))
        }
    }
}

//! The first byte of working buffer `buffer`, a file's text past translation phase 2 (section 5).
def pp_buffer_data(pp : Preprocessor; buffer : int) : uint8 const? => pp.buffer_data[buffer]

//! The line splices inside `len` bytes at `at` of the file buffer `buffer`, a token's spelling past translation phase
//! 2: their count in `x` and, when there is one, the column past the last byte in `y` - the bytes after the last
//! splice's newline; `int2(0, 0)` for none.
[arch(at="ARCHITECTURE.md#pp-phases"), cold_path]
def pp_spliced_end(pp : Preprocessor; buffer, at, len : int) : int2 {
    return spliced_end(pp.lx.splices, at, len) if (buffer == pp.state.buffer)
    var r = int2(0, 0)
    pp.closed_splices |> get(buffer) $(splices) {
        r = spliced_end(splices, at, len)
    }
    return r
}

// the splices of `splices` inside `len` working-buffer bytes at `at` and the column past the last byte
def private spliced_end(splices : array<PpSplice>; at, len : int) : int2 {
    var r = int2(0, 0)
    for (sp in splices) {
        break if (sp.at >= at + len)
        if (sp.at >= at) {
            r = int2(r.x + 1, at + len - sp.at + 1)
        }
    }
    return r
}

//! The bytes of token `t`'s spelling: of a file, valid for the unit's life; of a macro body, until
//! the next `#define` grows the pool; of the expansion's pool, until the next `pp_next_token`; of a
//! symbol, for the interner's life. An identifier a UCN spells is its name in UTF-8, as clang's
//! `-E` prints it (`ARCHITECTURE.md#pp-tokens`).
[arch(at="ARCHITECTURE_PP.md#pp-directives")]
def pp_span_of(var pp : Preprocessor; t : PpOutToken) : tuple<data : uint8 const?; len : int> {
    if (spelled_by_ucn(pp, t)) {
        let name = pp_symbol_text(pp.lx, t.tok.sym)
        return (data = unsafe(reinterpret<uint8 const?>(name)), len = length(name))
    }
    if (t.spelled == PpSpelled.source) {
        return (data = unsafe(pp.buffer_data[t.buffer] + t.at), len = t.len)
    } elif (t.spelled == PpSpelled.body) {
        return (data = unsafe(addr(pp.macro_text[t.at])), len = t.len)
    } elif (t.spelled == PpSpelled.scratch) {
        return (data = unsafe(addr(pp.expansion.text[t.at])), len = t.len)
    }
    let name = pp_symbol_text(pp.lx, t.tok.sym)
    return (data = unsafe(reinterpret<uint8 const?>(name)), len = length(name))
}

//! The bytes of the token `pp_next_token` read, as `pp_span_of` gives them.
def pp_token_span(var pp : Preprocessor) : tuple<data : uint8 const?; len : int> => pp_span_of(pp, pp.tok)

// whether `t` is an identifier of a file or a macro body whose spelling holds a UCN: its name is
// shorter than its bytes
def private spelled_by_ucn(pp : Preprocessor; t : PpOutToken) : bool {
    return (t.tok.kind == int(PpTok.IDENTIFIER) && t.tok.sym >= 0 && (t.spelled == PpSpelled.source || t.spelled == PpSpelled.body)
        && pp_symbol_length(pp.lx, t.tok.sym) != t.len)
}

//! The text of token `t`'s spelling, a new string.
def pp_spelling_of(var pp : Preprocessor; t : PpOutToken) : string {
    return pp_symbol_text(pp.lx, t.tok.sym) if (t.spelled == PpSpelled.symbol || spelled_by_ucn(pp, t))
    let span = pp_span_of(pp, t)
    return build_string() $(var out) {
        for (i in range(span.len)) {
            out |> write_char(int(unsafe(span.data[i])))
        }
    }
}

//! The text of the token `pp_next_token` read.
def pp_token_spelling(var pp : Preprocessor) : string => pp_spelling_of(pp, pp.tok)

//! The name of symbol `sym`.
def pp_name(var pp : Preprocessor; sym : int) : string => pp_symbol_text(pp.lx, sym)

//! Whether the macro `sym` is defined now.
def pp_defined(pp : Preprocessor; sym : int) : bool => key_exists(pp.macro_of, sym)

//! The macro the name `name` defines now, by index in `pp.macros`; -1 when none.
def pp_macro_index(var pp : Preprocessor; name : string) : int => pp.macro_of?[intern_text(pp, name)] ?? -1

//! The body of macro `m`, spelled as `held_text` spells it.
def pp_macro_body_text(pp : Preprocessor; m : PpMacro) : string {
    let body <- [for (i in range(m.first, m.first + m.count)); pp.macro_body[i]]
    return held_text(body, pp.macro_text)
}

// Conditionals

def private push_cond(var pp : Preprocessor; value : int; at : PpToken; undecided : bool) {
    let outer = !skipping(pp)
    pp.conds |> push(PpCond(active = outer && value == 1, taken = !outer || value == 1, undecided = undecided,
                            file = at.file, line = at.line, col = at.col))
}

//! the guard pattern of `#if`'s line as written, before its macros expand: `!defined X` or
//! `!defined(X)`; the macro, -1 when not. A pattern a macro produces is no guard, as in clang
[arch(at="ARCHITECTURE_PP.md#pp-guards")]
def private if_guard_sym(pp : Preprocessor) : int {
    let n = length(pp.line)
    return -1 if (n < 3 || pp.line[0].kind != int(PpTok.EXCLAIM) || pp.line[1].sym != pp.sym_defined)
    if (n == 3 && pp.line[2].kind == int(PpTok.IDENTIFIER)) {
        return pp.line[2].sym
    }
    if (n == 5 && pp.line[2].kind == int(PpTok.LPAREN) && pp.line[3].kind == int(PpTok.IDENTIFIER) && pp.line[4].kind == int(PpTok.RPAREN)) {
        return pp.line[3].sym
    }
    return -1
}

// whether macro `sym` is defined and its definition was made in an undecided group
def private macro_undecided(pp : Preprocessor; sym : int) : bool {
    let m = pp.macro_of?[sym] ?? -1
    return m >= 0 && pp.macros[m].undecided
}

// the index in `pp.line` past the first token of kind `close` from `i`; the line's length when none
def private line_past(pp : Preprocessor; i, close : int) : int {
    var k = i
    while (k < length(pp.line) && pp.line[k].kind != close) {
        k++
    }
    return k < length(pp.line) ? k + 1 : k
}

//! with no expansion set, whether the condition in `pp.line` reads a macro otherwise than clang:
//! it names an object-like macro, or a function-like one before `(`, or a builtin name the
//! expansion replaces (`PP_EXPANDED_BUILTINS`), outside `defined`'s operand,
//! the operand of a query clang reads unexpanded and `__has_include`'s `< ... >`; or `defined` asks
//! for a macro defined in an undecided group
def private line_undecided(pp : Preprocessor) : bool {
    let n = length(pp.line)
    var i = 0
    while (i < n) {
        let h = pp.line[i]
        i++
        continue if (h.kind != int(PpTok.IDENTIFIER))
        let paren = i < n && pp.line[i].kind == int(PpTok.LPAREN)
        if (h.sym == pp.sym_defined) {
            i += paren ? 1 : 0
            if (i < n && pp.line[i].kind == int(PpTok.IDENTIFIER)) {
                return true if (macro_undecided(pp, pp.line[i].sym))
                i++
            }
        } elif (paren && key_exists(pp.unexpanded_query, h.sym)) {
            i = line_past(pp, i, int(PpTok.RPAREN))
        } elif (paren && (h.sym == pp.sym_has_include || h.sym == pp.sym_has_include_next || h.sym == pp.sym_has_embed)
                && i + 1 < n && pp.line[i + 1].kind == int(PpTok.LESS)) {
            i = line_past(pp, i + 1, int(PpTok.GREATER))
        } elif (pp_defined(pp, h.sym)) {
            return true if (paren || !pp.macros[pp.macro_of?[h.sym] ?? -1].function_like)
        } elif (key_exists(pp.expanded_builtin, h.sym)) {
            return true
        }
    }
    return false
}

//! whether a conditional line is undecided (`undecided`: what `line_undecided` or the name it asks
//! for answered, with no expansion set); an undecided line records the tokens handed out before it
def private mark_undecided(var pp : Preprocessor; undecided : bool) : bool {
    if (undecided && pp.expansion == null) {
        pp.unexpanded |> push(pp.emitted)
        return true
    }
    return false
}

// whether token `k` of `pp.line`, or the token before it, names a macro
def private near_macro(pp : Preprocessor; k : int) : bool {
    let h = pp.line[k]
    let before = k > 0 ? pp.line[k - 1] : h
    return (h.kind == int(PpTok.IDENTIFIER) && pp_defined(pp, h.sym)) || (before.kind == int(PpTok.IDENTIFIER) && pp_defined(pp, before.sym))
}

//! Whether `sym` is defined: a macro, or a builtin name of the expansion (`__FILE__`, the `__has_*`
//! family) that no `#undef` removed, as `defined` and `#ifdef` answer in clang.
def pp_is_defined(var pp : Preprocessor; sym : int) : bool => pp_defined(pp, sym) || (pp.expansion != null && pp.expansion->is_builtin(pp, sym))

//! the header name the tokens `first` to `last` of `pp.line` spell: one `"..."` string literal, or
//! the spellings from `<` to `>` joined, a blank where a token has space, as clang builds the name
def private line_header_name(pp : Preprocessor; first, last : int) : string {
    return held_spelling(pp.line[first], pp.line_text) if (first == last)
    return build_string() $(var out) {
        out |> write("<")
        for (i in range(first + 1, last + 1)) {
            if (pp.line[i].has_space) {
                out |> write(" ")
            }
            out |> write(held_spelling(pp.line[i], pp.line_text))
        }
    }
}

//! where `#include_next` and `__has_include_next` search from: past the current inclusion's
//! include-path folder; 0 with the reason when there is none (the main file, or a file found by an
//! absolute path or by the main file's folder)
def private next_search_from(pp : Preprocessor) : tuple<from : int; why : string> {
    let found_at = pp.state.found_at
    return (from = 0, why = "in primary source file; will search from start of include path") if (empty(pp.frames))
    return (from = 0, why = "in file found relative to primary source file or found by absolute path; will search from start of include path") if (found_at < 0)
    return (from = found_at + 1, why = "")
}

//! the file `__has_embed`'s `name` names, looked up as clang's `LookupEmbedFile` with no
//! `--embed-dir`: an absolute name as it stands, a `"..."` one from the includer's directory, then
//! from the working directory, a device file too; "" when none has it
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-queries")]
def private embed_file(var pp : Preprocessor; name : string; angled : bool) : string {
    let as_named = normalized_path(name)
    let absolute = starts_with(name, "/")
    return "" if (angled && !absolute)
    if (!absolute) {
        let local = normalized_path(path_join(pp.state.dir, name))
        return local if (probe_file(pp, local) || pp.provider->device(local))
    }
    return probe_file(pp, as_named) || pp.provider->device(as_named) ? as_named : ""
}

//! the answer of `__has_include` (`next`: `__has_include_next`) for the header name of
//! `pp.line`'s tokens `first` to `last`: 1 when the search finds a file; `embed`: the size of
//! `__has_embed`'s file, -1 for none
[arch(at="ARCHITECTURE_EVAL.md#pp-eval-queries")]
def private include_answer(var pp : Preprocessor; first, last : int; next, embed : bool) : int {
    let spelled = line_header_name(pp, first, last)
    let name = slice(spelled, 1, length(spelled) - 1)
    let angled = first_character(spelled) == '<'
    if (!embed) {
        var tried : array<string>
        return empty(search_file(pp, name, angled, next ? next_search_from(pp).from : 0, tried)._0) ? 0 : 1
    }
    let found = embed_file(pp, name, angled)
    var bytes : array<uint8>
    return -1 if (empty(found) || !pp.provider->read(found, bytes))
    return length(bytes)
}

//! The `#if`/`#elif` condition of `pp.line` through the evaluator (`pp_eval.das`): 1 or 0, and -1
//! when an error fails it, so its group is skipped as clang skips it. Its diagnostics go to
//! `pp.diags` at their tokens, those of an `undecided` line at or just past a macro name marked so.
[arch(at="ARCHITECTURE_PP.md#pp-if-hook")]
def private eval_condition(var pp : Preprocessor; undecided : bool) : int {
    load_eval(pp)
    let result = pp_eval_condition(pp.eval) $(what, sym, first, last) {
        return eval_answer(pp, what, sym, first, last)
    }
    report_eval(pp, undecided)
    return -1 if (result.failed)
    return result.value ? 1 : 0
}

//! `pp.line` as the evaluator's tokens and text
def private load_eval(var pp : Preprocessor) {
    pp.eval.toks |> clear()
    pp.eval.toks |> reserve(length(pp.line))
    for (h in pp.line) {
        pp.eval.toks |> push(PpEvalToken(kind = h.kind, sym = h.sym, at = h.at, len = h.len, expanded_defined = h.expanded_defined))
    }
    pp.eval.text |> clear()
    pp.eval.text |> reserve(length(pp.line_text))
    pp.eval.text |> push_from(pp.line_text)
}

//! the directive layer's answer to the evaluator's question `what` (`PpEvalAsk`)
def private eval_answer(var pp : Preprocessor; what : PpEvalAsk; sym, first, last : int) : int {
    if (what == PpEvalAsk.defined) {
        return pp_is_defined(pp, sym) ? 1 : 0
    } elif (what == PpEvalAsk.next_start) {
        let why = next_search_from(pp).why
        if (!empty(why)) {
            diagnose_held(pp, PpSeverity.warning, pp.line[first], "#include_next {why}")
        }
        return 0
    } elif (what == PpEvalAsk.builtin) {
        return pp.expansion == null || pp.expansion->is_builtin(pp, sym) ? 1 : 0
    }
    return include_answer(pp, first, last, what == PpEvalAsk.has_include_next, what == PpEvalAsk.has_embed)
}

//! the evaluator's diagnostics into `pp.diags` at their tokens of `pp.line`, those of an
//! `undecided` line at or just past a macro name marked so
def private report_eval(var pp : Preprocessor; undecided : bool) {
    for (d in pp.eval.diags) {
        let severity = d.error ? PpSeverity.error : PpSeverity.warning
        if (d.token >= 0) {
            var place = pp.line[d.token]
            if (d.past) {
                place.col += place.len
                place.offset += place.len
            } elif (d.shift > 0 && place.spelling.line == 0) {
                let moved = pp_place_past(pp.lx, PpPlace(file = place.file, offset = place.offset, line = place.line, col = place.col), d.shift)
                place.offset = moved.offset
                place.line = moved.line
                place.col = moved.col
            }
            let kept = length(pp.diags)
            diagnose_held(pp, severity, place, d.what)
            if (length(pp.diags) > kept) {
                pp.diags[kept].undecided ||= undecided && near_macro(pp, d.token)
            }
        } else {
            diagnose_at(pp, severity, line_end_tok(pp), d.what)
        }
    }
}

//! a directive outside the guard's group ends the file's chance of an include guard
def private guard_touched(var pp : Preprocessor) {
    if (pp.state.guard != GuardState.inside) {
        pp.state.guard = GuardState.none
    }
}

def private guard_opened(var pp : Preprocessor; sym : int) {
    if (pp.state.guard == GuardState.start && length(pp.conds) == pp.state.cond_base + 1 && sym >= 0) {
        pp.state.guard = GuardState.inside
        pp.state.guard_sym = sym
    } else {
        guard_touched(pp)
    }
}

//! `#ifdef`, `#ifndef` (`negate`), and `#elifdef`/`#elifndef` through `do_elif`: the macro named, or
//! -1 with a diagnostic
def private read_macro_name(var pp : Preprocessor) : int {
    if (!next_on_line(pp)) {
        diagnose_at(pp, PpSeverity.error, line_end_tok(pp), "macro name missing")
        return -1
    }
    if (pp.lx.tok.kind != int(PpTok.IDENTIFIER)) {
        diagnose(pp, PpSeverity.error, "macro name must be an identifier")
        skip_rest(pp)
        return -1
    }
    return pp.lx.tok.sym
}

def private do_ifdef(var pp : Preprocessor; at : PpToken; negate : bool) {
    let name = negate ? "ifndef" : "ifdef"
    let sym = read_macro_name(pp)
    if (sym >= 0) {
        extra_tokens(pp, name)
    }
    let undecided = mark_undecided(pp, sym >= 0 && macro_undecided(pp, sym))
    push_cond(pp, sym >= 0 && pp_is_defined(pp, sym) != negate ? 1 : 0, at, undecided)
    if (negate) {
        guard_opened(pp, sym)
    }
}

//! the macros of the `#if` expression in `pp.line` expanded, `defined`'s operands left alone
[arch(at="ARCHITECTURE_PP.md#pp-if-hook")]
def private expand_condition(var pp : Preprocessor) {
    if (pp.expansion != null) {
        pp.expansion->expand_line(pp, true)
    } else {
        split_header_name_ends(pp)
    }
}

//! what a token ending an angled header name leaves after its first `>` byte, as clang's
//! header-name lexer stops there: 0 for a `>`, the kind of the rest for a `>>`, `>=` or `>>=`, -1
//! for a token that does not end the name
[arch(at="ARCHITECTURE_EVAL.md#pp-header-name-split")]
def pp_header_name_rest(kind : int) : int {
    return 0 if (kind == int(PpTok.GREATER))
    return int(PpTok.GREATER) if (kind == int(PpTok.SHR))
    return int(PpTok.ASSIGN) if (kind == int(PpTok.GE))
    return kind == int(PpTok.SHR_ASSIGN) ? int(PpTok.GE) : -1
}

//! with no expansion set, an include query's `<` on the line closed by a `>>`, `>=` or `>>=`
//! before any `>`: that token split into its `>` and the rest, as the expansion splits it
[arch(at="ARCHITECTURE_EVAL.md#pp-header-name-split")]
def private split_header_name_ends(var pp : Preprocessor) {
    var i = 0
    while (i + 2 < length(pp.line)) {
        let h = pp.line[i]
        i++
        continue if (h.kind != int(PpTok.IDENTIFIER) || pp.line[i].kind != int(PpTok.LPAREN) || pp.line[i + 1].kind != int(PpTok.LESS)
                     || (h.sym != pp.sym_has_include && h.sym != pp.sym_has_include_next && h.sym != pp.sym_has_embed))
        var k = i + 2
        while (k < length(pp.line) && pp_header_name_rest(pp.line[k].kind) < 0) {
            k++
        }
        if (k < length(pp.line) && pp_header_name_rest(pp.line[k].kind) > 0) {
            var rest = pp.line[k]
            rest.kind = pp_header_name_rest(rest.kind)
            rest.offset++
            rest.col++
            rest.at++
            rest.len--
            rest.has_space = false
            pp.line[k].kind = int(PpTok.GREATER)
            pp.line[k].len = 1
            pp.line |> push(rest, k + 1)
        }
        i = k
    }
}

def private do_if(var pp : Preprocessor; at : PpToken) {
    read_line(pp, false)
    let guard = if_guard_sym(pp)
    expand_condition(pp)
    let undecided = mark_undecided(pp, line_undecided(pp))
    push_cond(pp, eval_condition(pp, undecided), at, undecided)
    guard_opened(pp, guard)
}

//! whether a `#elif`/`#else`/`#endif` has a conditional of this file to close
def private has_open_cond(var pp : Preprocessor; at : PpToken; name : string) : bool {
    if (length(pp.conds) > pp.state.cond_base) {
        return true
    }
    diagnose_at(pp, PpSeverity.error, at, "#{name} without #if")
    skip_rest(pp)
    return false
}

//! the guard's own conditional gets another group: no include guard
def private guard_branched(var pp : Preprocessor) {
    if (pp.state.guard == GuardState.inside && length(pp.conds) == pp.state.cond_base + 1) {
        pp.state.guard = GuardState.none
    }
}

def private do_elif(var pp : Preprocessor; at : PpToken; d : PpDirective) {
    let name = d == PpDirective.hash_elif ? "elif" : d == PpDirective.hash_elifdef ? "elifdef" : "elifndef"
    if (d != PpDirective.hash_elif) {
        diagnose_at(pp, PpSeverity.warning, at, "use of a '#{name}' directive is a C23 extension")
    }
    return if (!has_open_cond(pp, at, name))
    guard_branched(pp)
    let top = length(pp.conds) - 1
    if (pp.conds[top].seen_else) {
        diagnose_at(pp, PpSeverity.error, at, "#{name} after #else")
    }
    if (pp.conds[top].taken) {
        skip_rest(pp)
        pp.conds[top].active = false
        return
    }
    pp.conds[top].active = true
    var value = false
    if (d == PpDirective.hash_elif) {
        read_line(pp, false)
        expand_condition(pp)
        let undecided = mark_undecided(pp, line_undecided(pp))
        value = eval_condition(pp, undecided) == 1
        pp.conds[top].undecided ||= undecided
    } else {
        let sym = read_macro_name(pp)
        if (sym >= 0) {
            extra_tokens(pp, name)
        }
        pp.conds[top].undecided ||= mark_undecided(pp, sym >= 0 && macro_undecided(pp, sym))
        value = sym >= 0 && pp_is_defined(pp, sym) == (d == PpDirective.hash_elifdef)
    }
    pp.conds[top].active = value
    pp.conds[top].taken = value
}

def private do_else(var pp : Preprocessor; at : PpToken) {
    return if (!has_open_cond(pp, at, "else"))
    guard_branched(pp)
    let top = length(pp.conds) - 1
    let was_skipped = pp.conds[top].taken && !pp.conds[top].active
    if (pp.conds[top].seen_else) {
        diagnose_at(pp, PpSeverity.error, at, "#else after #else")
    }
    let opens = !pp.conds[top].taken
    pp.conds[top].active = !was_skipped
    if (was_skipped) {
        skip_rest(pp)
    } else {
        extra_tokens(pp, "else")
    }
    pp.conds[top].active = opens
    pp.conds[top].taken = true
    pp.conds[top].seen_else = true
}

def private do_endif(var pp : Preprocessor; at : PpToken) {
    return if (!has_open_cond(pp, at, "endif"))
    pp.conds |> pop()
    let quiet = skipping(pp)
    if (pp.state.guard == GuardState.inside && length(pp.conds) == pp.state.cond_base) {
        pp.state.guard = GuardState.closed
    }
    if (quiet) {
        skip_rest(pp)
    } else {
        extra_tokens(pp, "endif")
    }
}

// Macro definitions

//! the parameter list after `(`, into `m`; false with a diagnostic when it is malformed
[arch(at="ARCHITECTURE_PP.md#pp-macros")]
def private read_params(var pp : Preprocessor; var m : PpMacro) : bool {
    let missing = "missing ')' in macro parameter list"
    if (!next_on_line(pp)) {
        diagnose_at(pp, PpSeverity.error, line_end_tok(pp), missing)
        return false
    }
    return true if (pp.lx.tok.kind == int(PpTok.RPAREN))
    while (true) {
        if (pp.lx.tok.kind == int(PpTok.ELLIPSIS)) {
            m.variadic = true
            m.params |> push(pp.sym_va_args)
            pp.va_args_param = true
        } elif (pp.lx.tok.kind != int(PpTok.IDENTIFIER)) {
            let rparen = pp.lx.tok.kind == int(PpTok.RPAREN)
            diagnose(pp, PpSeverity.error, rparen ? "expected identifier in macro parameter list" : "invalid token in macro parameter list")
            return false
        } elif (find_index(m.params, pp.lx.tok.sym) >= 0) {
            let name = pp_name(pp, pp.lx.tok.sym)
            diagnose(pp, PpSeverity.error, "duplicate macro parameter name '{name}'")
            return false
        } else {
            m.params |> push(pp.lx.tok.sym)
        }
        if (!next_on_line(pp)) {
            diagnose_at(pp, PpSeverity.error, line_end_tok(pp), m.variadic ? missing : "expected comma in macro parameter list")
            return false
        }
        if (!m.variadic && pp.lx.tok.kind == int(PpTok.ELLIPSIS)) {
            m.variadic = true
            if (!next_on_line(pp)) {
                diagnose_at(pp, PpSeverity.error, line_end_tok(pp), missing)
                return false
            }
        }
        return true if (pp.lx.tok.kind == int(PpTok.RPAREN))
        if (m.variadic || pp.lx.tok.kind != int(PpTok.COMMA)) {
            diagnose(pp, PpSeverity.error, m.variadic ? missing : "expected comma in macro parameter list")
            return false
        }
        if (!next_on_line(pp)) {
            diagnose_at(pp, PpSeverity.error, line_end_tok(pp), missing)
            return false
        }
    }
    return false
}

//! the body's own errors in clang's order - in a function-like macro a `#` before no parameter
//! (`__VA_OPT__` is one) and a malformed `__VA_OPT__` (`va_opt_error`), read left to right, then `##`
//! at the start and at the end - with the body index clang places it at, one past the body for the
//! line's end
[arch(at="ARCHITECTURE_PP.md#pp-macros")]
def private body_error(pp : Preprocessor; m : PpMacro) : tuple<what : string; at : int> {
    return (what = "", at = 0) if (m.count == 0)
    let last = m.first + m.count - 1
    if (m.function_like) {
        for (i in range(m.first, last + 1)) {
            if (pp.macro_body[i].kind == int(PpTok.IDENTIFIER) && pp.macro_body[i].sym == pp.sym_va_opt) {
                let checked = va_opt_error(pp, i, last)
                return checked if (!empty(checked.what))
            } elif (pp.macro_body[i].kind == int(PpTok.HASH) && (i == last || pp.macro_body[i + 1].kind != int(PpTok.IDENTIFIER)
                    || (find_index(m.params, pp.macro_body[i + 1].sym) < 0 && pp.macro_body[i + 1].sym != pp.sym_va_opt))) {
                return (what = "'#' is not followed by a macro parameter", at = i + 1)
            }
        }
    }
    if (pp.macro_body[m.first].kind == int(PpTok.HASHHASH)) {
        return (what = "'##' cannot appear at start of macro expansion", at = m.first)
    }
    if (pp.macro_body[last].kind == int(PpTok.HASHHASH)) {
        return (what = "'##' cannot appear at end of macro expansion", at = last)
    }
    return (what = "", at = 0)
}

// how clang names the token at body index `i` in "missing ')' after ...": a literal by its prefix's
// kind, a token no other kind takes `<unknown>`
def private token_named(pp : Preprocessor; i : int) : string {
    let k = pp.macro_body[i].kind
    return "identifier" if (k == int(PpTok.IDENTIFIER))
    return "<numeric_constant>" if (k == int(PpTok.PP_NUMBER))
    return "<unknown>" if (k == int(PpTok.OTHER))
    let spelled = held_spelling(pp.macro_body[i], pp.macro_text)
    return "'{spelled}'" if (k != int(PpTok.STRING_LITERAL) && k != int(PpTok.CHAR_CONSTANT))
    let prefix = starts_with(spelled, "u8") ? "utf8_" : starts_with(spelled, "u") ? "utf16_" : starts_with(spelled, "U") ? "utf32_" : starts_with(spelled, "L") ? "wide_" : ""
    return k == int(PpTok.STRING_LITERAL) ? "<{prefix}string_literal>" : "<{prefix}char_constant>"
}

//! the `__VA_OPT__` at body index `at` of a function-like macro as clang checks it at the
//! `#define`: a `(` after it, a `)` closing it before the body ends, no `__VA_OPT__` inside and no
//! `##` at either end of its contents; clang's error and the body index it stands at, one past the
//! body for the line's end, or no error
[arch(at="ARCHITECTURE_PP.md#pp-macros")]
def private va_opt_error(pp : Preprocessor; at, last : int) : tuple<what : string; at : int> {
    if (at == last || pp.macro_body[at + 1].kind != int(PpTok.LPAREN)) {
        return (what = "missing '(' following __VA_OPT__", at = at + 1)
    }
    var depth = 0
    for (i in range(at + 1, last + 1)) {
        let k = pp.macro_body[i].kind
        if (k == int(PpTok.IDENTIFIER) && pp.macro_body[i].sym == pp.sym_va_opt) {
            return (what = "__VA_OPT__ cannot be nested within its own replacement tokens", at = i)
        }
        if (k == int(PpTok.HASHHASH) && i == at + 2) {
            return (what = "'##' cannot appear at start of __VA_OPT__ argument", at = i)
        }
        depth += k == int(PpTok.LPAREN) ? 1 : k == int(PpTok.RPAREN) ? -1 : 0
        if (depth == 0) {
            return (what = pp.macro_body[i - 1].kind == int(PpTok.HASHHASH) ? "'##' cannot appear at end of __VA_OPT__ argument" : "", at = i)
        }
    }
    return (what = "missing ')' after {token_named(pp, last == at + 1 ? at : last)}", at = last + 1)
}

//! Whether two definitions of one name are the same (C11 6.10.3p2): parameters, spellings, and
//! whitespace between the body's tokens
def pp_same_definition(pp : Preprocessor; a, b : PpMacro) : bool {
    return false if (a.function_like != b.function_like || a.variadic != b.variadic || length(a.params) != length(b.params) || a.count != b.count)
    for (x, y in a.params, b.params) {
        return false if (x != y)
    }
    for (i in range(a.count)) {
        let x = pp.macro_body[a.first + i]
        let y = pp.macro_body[b.first + i]
        return false if (x.kind != y.kind || x.len != y.len || (i > 0 && x.has_space != y.has_space))
        for (k in range(x.len)) {
            return false if (pp.macro_text[x.at + k] != pp.macro_text[y.at + k])
        }
    }
    return true
}

def private do_define(var pp : Preprocessor) {
    if (!next_on_line(pp)) {
        diagnose_at(pp, PpSeverity.error, line_end_tok(pp), "macro name missing")
        return
    }
    if (pp.lx.tok.kind != int(PpTok.IDENTIFIER) || pp.lx.tok.sym == pp.sym_defined) {
        diagnose(pp, PpSeverity.error, pp.lx.tok.kind != int(PpTok.IDENTIFIER) ? "macro name must be an identifier" : "'defined' cannot be used as a macro name")
        skip_rest(pp)
        return
    }
    let name_at = pp.lx.tok
    var m = PpMacro(name = pp.lx.tok.sym, file = pp.lx.tok.file, line = pp.lx.tok.line, col = pp.lx.tok.col,
                    first = length(pp.macro_body), undecided = pp_in_undecided_group(pp), buffer = pp.state.buffer,
                    at = pp.lx.flex.tok.start, stop = pp.lx.flex.tok.start + pp.lx.flex.tok.len)
    var more = next_on_line(pp)
    if (more && pp.lx.tok.kind == int(PpTok.LPAREN) && !pp.lx.tok.has_space) {
        m.function_like = true
        if (!read_params(pp, m)) {
            pp.va_args_param = false
            skip_rest(pp)
            return
        }
        m.stop = pp.lx.flex.tok.start + pp.lx.flex.tok.len
        more = next_on_line(pp)
    } elif (more && !pp.lx.tok.has_space) {
        diagnose(pp, PpSeverity.warning, "ISO C99 requires whitespace after the macro name")
    }
    while (more) {
        hold(pp, pp.macro_body, pp.macro_text)
        m.stop = pp.lx.flex.tok.start + pp.lx.flex.tok.len
        more = next_on_line(pp)
    }
    pp.va_args_param = false
    m.count = length(pp.macro_body) - m.first
    let error = body_error(pp, m)
    if (!empty(error.what)) {
        if (error.at > m.first + m.count - 1) {
            diagnose_at(pp, PpSeverity.error, line_end_tok(pp), error.what)
        } else {
            diagnose_held(pp, PpSeverity.error, pp.macro_body[error.at], error.what)
        }
        return
    }
    let old = pp.macro_of?[m.name] ?? -1
    if (old >= 0 && language_builtin(pp, old)) {
        diagnose_at(pp, PpSeverity.warning, name_at, "redefining builtin macro")
    } elif (old >= 0 && !pp_same_definition(pp, pp.macros[old], m)) {
        diagnose_at(pp, PpSeverity.warning, name_at, "'{pp_name(pp, m.name)}' macro redefined")
    } elif (old < 0 && pp.expansion != null) {
        pp.expansion->macro_changed(pp, name_at, false)
    }
    pp.macro_of |> insert(m.name, length(pp.macros))
    pp.macros |> emplace(m)
}

//! whether macro `m` is one the language defines, as clang's `isLanguageDefinedBuiltin` reads it: a
//! predefined `__STDC...` macro, which a `#define` or `#undef` warns of
def private language_builtin(var pp : Preprocessor; m : int) : bool => pp.files[pp.macros[m].file].path == PP_BUILTIN_NAME && starts_with(pp_name(pp, pp.macros[m].name), "__STDC")

def private do_undef(var pp : Preprocessor) {
    if (!next_on_line(pp)) {
        diagnose_at(pp, PpSeverity.error, line_end_tok(pp), "macro name missing")
        return
    }
    if (pp.lx.tok.kind != int(PpTok.IDENTIFIER) || pp.lx.tok.sym == pp.sym_defined) {
        diagnose(pp, PpSeverity.error, pp.lx.tok.kind != int(PpTok.IDENTIFIER) ? "macro name must be an identifier" : "'defined' cannot be used as a macro name")
        skip_rest(pp)
        return
    }
    let old = pp.macro_of?[pp.lx.tok.sym] ?? -1
    if (old >= 0 && language_builtin(pp, old)) {
        diagnose(pp, PpSeverity.warning, "undefining builtin macro")
    }
    if (pp.expansion != null) {
        pp.expansion->macro_changed(pp, pp.lx.tok, true)
    }
    pp.macro_of |> erase(pp.lx.tok.sym)
    extra_tokens(pp, "undef")
}

// #include

//! the file `name` names, searched as clang does: a `"..."` name first in the includer's
//! directory, then the include path from `from` on; "" and the folders searched when none has it.
//! The second value is the include-path folder it was found in; a file found in the includer's
//! directory has the includer's.
[arch(at="ARCHITECTURE_PP.md#pp-search")]
def private search_file(var pp : Preprocessor; name : string; angled : bool; from : int; var tried : array<string>) : tuple<string; int> {
    if (starts_with(name, "/")) {
        let path = normalized_path(name)
        return (path, -1) if (probe_file(pp, path))
        tried |> push(name)
        return ("", -1)
    }
    if (!angled && from == 0) {
        let dir = pp.state.dir
        let path = searched_path(dir, name)
        return (path, pp.state.found_at) if (probe_file(pp, path))
        tried |> push(dir)
    }
    tried |> reserve(length(tried) + length(pp.search))
    for (i in range(from, length(pp.search))) {
        let path = searched_path(pp.search[i], name)
        return (path, i) if (probe_file(pp, path))
        tried |> push(pp.search[i])
    }
    return ("", -1)
}

def private record_inclusion(var pp : Preprocessor; at : PpToken; spelled : string; file : int; skip : PpIncludeSkip) {
    pp.inclusions |> push(PpInclusion(file = file, spelled = spelled, from = pp.state.file, line = at.line, col = at.col, skip = skip))
}

//! the include that found no file, or no readable one: a fatal error, so the unit ends here
def private include_failed(var pp : Preprocessor; at : PpToken; spelled, what : string) {
    diagnose_at(pp, PpSeverity.fatal, at, what)
    record_inclusion(pp, at, spelled, -1, PpIncludeSkip.not_found)
    pp.fatal = true
}

//! read the file `spelled` names, unless its `#pragma once` or include guard says it adds
//! nothing; `#import` (`import`) marks it once first
[arch(at="ARCHITECTURE_PP.md#pp-search")]
def private enter_file(var pp : Preprocessor; at : PpToken; spelled : string; from : int; import : bool) {
    let angled = first_character(spelled) == '<'
    let name = slice(spelled, 1, length(spelled) - 1)
    if (empty(name)) {
        diagnose_at(pp, PpSeverity.error, at, "empty filename")
        return
    }
    if (length(pp.frames) >= PP_MAX_INCLUDE_DEPTH - 1) {
        diagnose_at(pp, PpSeverity.error, at, "#include nested too deeply")
        record_inclusion(pp, at, spelled, -1, PpIncludeSkip.too_deep)
        return
    }
    var tried : array<string>
    let found = search_file(pp, name, angled, from, tried)
    if (empty(found._0)) {
        include_failed(pp, at, spelled, "'{pp_printable_text(name)}' file not found")
        return
    }
    let identity = pp.provider->identity(found._0)
    var id = pp.file_of?[identity] ?? -1
    if (id >= 0 && import) {
        pp.files[id].once = true
    }
    if (id >= 0 && pp.files[id].once && pp.files[id].entered > 0) {
        record_inclusion(pp, at, spelled, id, PpIncludeSkip.pragma_once)
        return
    }
    if (id >= 0 && pp.files[id].guard >= 0 && pp_defined(pp, pp.files[id].guard)) {
        record_inclusion(pp, at, spelled, id, PpIncludeSkip.guard)
        return
    }
    var bytes : array<uint8>
    if (!pp.provider->read(found._0, bytes)) {
        include_failed(pp, at, spelled, "cannot read '{found._0}'")
        return
    }
    if (id < 0) {
        id = register_file(pp, found._0, identity)
        pp.files[id].once = import
    }
    record_inclusion(pp, at, spelled, id, PpIncludeSkip.none)
    let in_system_header = pp_system_line(pp, pp.state.file, at.line) || (found._1 >= 0 && found._1 >= pp.system_from)
    let include_at = PpDiagnostic(file = at.file, offset = at.offset, line = at.line, col = at.col, pname = pp.state.pname,
                                  pline = presumed_line(pp, at.line), undecided = pp_in_undecided_group(pp))
    push_file(pp, id, found._0, found._1, bytes, include_at)
    pp.files[id].system_lines |> clear()
    if (in_system_header) {
        pp.files[id].system_lines |> push(1)
    }
}

//! `#embed` (C23 6.10.4, clang's extension under C17): its resource named as `#include` names a
//! file - macro-expanded tokens under PP.3 -, its parameters (`pp_embed_params`), and the bytes
//! kept handed out as clang's `-E` prints them (`embed_tokens`)
[arch(at="ARCHITECTURE_EVAL_EMBED.md#pp-embed")]
def private do_embed(var pp : Preprocessor; hash, at : PpToken) {
    diagnose_at(pp, PpSeverity.warning, at, "#embed is a C23 extension")
    if (!pp_next_header_name(pp.lx) || pp.lx.tok.at_bol) {
        pp.pending = true
        diagnose_at(pp, PpSeverity.error, line_end_tok(pp), "expected \"FILENAME\" or <FILENAME>")
        return
    }
    consumed_on_line(pp)
    read_line(pp, true)
    if (pp.expansion != null) {
        pp.expansion->expand_line(pp, false)
    } else {
        for (h in pp.line) {
            if (h.kind == int(PpTok.IDENTIFIER) && pp_defined(pp, h.sym)) {
                diagnose_at(pp, PpSeverity.error, at, "#embed of macro-expanded tokens needs PP.3: {held_text(pp.line, pp.line_text)}")
                return
            }
        }
    }
    let n = length(pp.line)
    var spelled = ""
    var used = 1
    if (n >= 1 && (pp.line[0].kind == int(PpTok.HEADER_NAME) || (pp.line[0].kind == int(PpTok.STRING_LITERAL) && pp.line_text[pp.line[0].at] == '"'u8))) {
        spelled = held_spelling(pp.line[0], pp.line_text)
    } elif (n >= 1 && pp.line[0].kind == int(PpTok.LESS)) {
        var close = 1
        while (close < n && pp.line[close].kind != int(PpTok.GREATER)) {
            close++
        }
        if (close == n) {
            diagnose_at(pp, PpSeverity.error, line_end_tok(pp), "expected '>'")
            return
        }
        spelled = line_header_name(pp, 0, close)
        used = close + 1
    }
    if (empty(spelled)) {
        diagnose_at(pp, PpSeverity.error, n >= 1 ? held_place(pp.line[0]) : line_end_tok(pp), "expected \"FILENAME\" or <FILENAME>")
        return
    }
    load_eval(pp)
    pp.eval.diags |> clear()
    pp.eval.pos = used
    pp.eval.in_text = false
    let params = pp_embed_params(pp.eval, false) $(what, sym, first, last) {
        return eval_answer(pp, what, sym, first, last)
    }
    report_eval(pp, false)
    return if (!params.ok)
    let name = slice(spelled, 1, length(spelled) - 1)
    if (empty(name)) {
        diagnose_held(pp, PpSeverity.error, pp.line[0], "empty filename")
        return
    }
    let found = embed_file(pp, name, first_character(spelled) == '<')
    if (!empty(found) && pp.provider->device(found)) {
        diagnose_held(pp, PpSeverity.error, pp.line[0], "device files are not yet supported by '#embed' directive")
        return
    }
    var bytes : array<uint8>
    if (empty(found) || !pp.provider->read(found, bytes)) {
        diagnose_held(pp, PpSeverity.fatal, pp.line[0], "'{pp_printable_text(name)}' file not found")
        pp.fatal = true
        return
    }
    embed_tokens(pp, hash, at, bytes, params)
}

//! the tokens an `#embed` at `at` hands out for the file `bytes` under `params`: the `if_empty`
//! tokens when no byte is kept, else the `prefix` tokens, each byte kept a decimal number with a
//! comma between, and the `suffix` tokens; none starts a line but the unit's first, and the first
//! token of the next line, right after the directive, starts none either, as clang's `-E` prints
[arch(at="ARCHITECTURE_EVAL_EMBED.md#pp-embed")]
def private embed_tokens(var pp : Preprocessor; hash, at : PpToken; bytes : array<uint8>; params : PpEmbedParams) {
    let count = int(pp_embed_size(long_length(bytes), params))
    var text : array<uint8>
    var toks : array<PpOutToken>
    text |> reserve(4 * count)
    toks |> reserve(2 * count + 8)
    let buffer = length(pp.buffer_data)
    if (count == 0) {
        embed_soup(pp, params.if_empty, buffer, text, toks)
    } else {
        embed_soup(pp, params.prefix, buffer, text, toks)
        let start = params.offset <= 0l ? 0 : int(params.offset)
        let first = length(text)
        for (k in range(count)) {
            if (k > 0) {
                toks |> push(embed_token(pp, at, int(PpTok.COMMA), buffer, length(text), 1, false))
                text |> push(','u8)
            }
            let digits = "{int(bytes[start + k])}"
            toks |> push(embed_token(pp, at, int(PpTok.PP_NUMBER), buffer, length(text), length(digits), k > 0))
            peek_data(digits) $(d) {
                for (c in d) {
                    text |> push(c)
                }
            }
        }
        pp.embed_runs |> push(PpEmbedRun(buffer = buffer, first = first, stop = length(text), hash_lines = hash.line - at.line, hash_col = hash.col))
        embed_soup(pp, params.suffix, buffer, text, toks)
    }
    return if (empty(toks))
    toks[0].tok.at_bol = pp.layer_tokens == 0 || line_started_last(pp)
    pp.closed |> emplace(text)
    var kept & = unsafe(pp.closed[length(pp.closed) - 1])
    pp.buffer_data |> push(unsafe(addr(kept[0])))
    pp.embedded <- toks
    pp.embedded_next = 0
    if (pp.pending && pp.lx.tok.kind != int(PpTok.EOF) && pp.lx.tok.kind != int(PpTok.HASH) && pp.lx.tok.line == pp.last_tok.line + 1) {
        pp.lx.tok.at_bol = false
    }
}

// whether clang's `-E` started a line after the last token handed out: a line marker
// (`marker_emitted`) after a first token, a ledger pragma it keeps (not `system_header` or
// `GCC dependency`, which it consumes) or a `#pragma pack`
def private line_started_last(pp : Preprocessor) : bool {
    let marker = pp.emitted > 0 && pp.marker_emitted == pp.emitted
    return true if (marker || (!empty(pp.packs) && pp.packs[length(pp.packs) - 1].emitted == pp.emitted))
    return false if (empty(pp.pragmas))
    let last & = unsafe(pp.pragmas[length(pp.pragmas) - 1])
    return (last.emitted == pp.emitted && !starts_with(last.text, "GCC system_header") && !starts_with(last.text, "clang system_header")
            && !starts_with(last.text, "GCC dependency"))
}

// one token of an embed's byte list at the directive `at`: `len` bytes at `offset` of `buffer`
def private embed_token(pp : Preprocessor; at : PpToken; kind, buffer, offset, len : int; space : bool) : PpOutToken {
    return PpOutToken(tok = PpToken(kind = kind, file = at.file, offset = at.offset, len = at.len, line = at.line, col = at.col, sym = -1, has_space = space),
                      pline = presumed_line(pp, at.line), pname = pp.state.pname, call = -1, spelled = PpSpelled.source, buffer = buffer,
                      at = offset, len = len)
}

// the tokens `soup.x` to `soup.y` of `pp.line` - an embed parameter's, a loop hint's count - appended to `toks`, their
// spellings to `text`; a name painted, as clang hands them out with expansion disabled
def private embed_soup(var pp : Preprocessor; soup : int2; buffer : int; var text : array<uint8>; var toks : array<PpOutToken>) {
    return if (soup.x < 0)
    toks |> reserve(length(toks) + soup.y - soup.x)
    for (i in range(soup.x, soup.y)) {
        let h & = unsafe(pp.line[i])
        toks |> push(PpOutToken(tok = PpToken(kind = h.kind, file = h.file, offset = h.offset, len = h.len, line = h.line, col = h.col, sym = h.sym,
                                              has_space = h.has_space),
                                pline = presumed_line(pp, h.line), pname = pp.state.pname, call = -1, spelled = PpSpelled.source,
                                buffer = buffer, at = length(text), len = h.len, painted = h.kind == int(PpTok.IDENTIFIER)))
        text |> reserve(length(text) + h.len)
        for (j in range(h.len)) {
            text |> push(pp.line_text[h.at + j])
        }
    }
}

//! the name of an inclusion directive `d`, as its diagnostics spell it
def private include_name(d : PpDirective) : string =>
    d == PpDirective.hash_include_next ? "include_next" : d == PpDirective.hash_import ? "import" : "include"

//! `#include`, `#include_next` and `#import`: a header name, or the tokens PP.3 expands into one
[arch(at="ARCHITECTURE_PP.md#pp-search")]
def private do_include(var pp : Preprocessor; at : PpToken; d : PpDirective) {
    var from = 0
    if (d == PpDirective.hash_include_next) {
        let start = next_search_from(pp)
        if (!empty(start.why)) {
            diagnose_at(pp, PpSeverity.warning, at, "#include_next {start.why}")
        }
        from = start.from
    }
    let name = include_name(d)
    if (!pp_next_header_name(pp.lx) || pp.lx.tok.at_bol) {
        pp.pending = true
        diagnose_at(pp, PpSeverity.error, line_end_tok(pp), "expected \"FILENAME\" or <FILENAME>")
        return
    }
    consumed_on_line(pp)
    if (pp.lx.tok.kind != int(PpTok.HEADER_NAME)) {
        read_line(pp, true)
        if (pp.expansion != null) {
            pp.expansion->expand_line(pp, false)
            include_expanded(pp, from, d)
            return
        }
        let text = held_text(pp.line, pp.line_text)
        diagnose_at(pp, PpSeverity.error, at, "#{name} of macro-expanded tokens needs PP.3: {text}")
        record_inclusion(pp, at, text, -1, PpIncludeSkip.needs_expansion)
        return
    }
    let spelled = pp_spelling(pp.lx)
    let name_at = pp.lx.tok
    extra_tokens(pp, name)
    enter_file(pp, name_at, spelled, from, d == PpDirective.hash_import)
}

//! `#include` of the macro-expanded tokens in `pp.line`: one `"..."` string literal, or the
//! spellings from `<` to `>` joined, a blank where a token has space, as clang builds the name
[arch(at="ARCHITECTURE_PP.md#pp-search")]
def private include_expanded(var pp : Preprocessor; from : int; d : PpDirective) {
    let n = length(pp.line)
    var spelled = ""
    var used = 0
    if (n >= 1 && pp.line[0].kind == int(PpTok.STRING_LITERAL) && pp.line_text[pp.line[0].at] == '"'u8) {
        spelled = line_header_name(pp, 0, 0)
        used = 1
    } elif (n >= 1 && pp.line[0].kind == int(PpTok.LESS)) {
        var close = 1
        while (close < n && pp.line[close].kind != int(PpTok.GREATER)) {
            close++
        }
        if (close == n) {
            diagnose_at(pp, PpSeverity.error, line_end_tok(pp), "expected '>'")
            return
        }
        spelled = line_header_name(pp, 0, close)
        used = close + 1
    }
    if (empty(spelled)) {
        diagnose_at(pp, PpSeverity.error, n >= 1 ? held_place(pp.line[0]) : line_end_tok(pp), "expected \"FILENAME\" or <FILENAME>")
        return
    }
    if (used < n) {
        diagnose_held(pp, PpSeverity.warning, pp.line[used], "extra tokens at end of #{include_name(d)} directive")
    }
    enter_file(pp, held_place(pp.line[0]), spelled, from, d == PpDirective.hash_import)
}

// #line

//! the digits `text[at .. at+len)` of a `#line` number as a value, read in place as clang reads it:
//! decimal into its 32-bit unsigned line, which wraps; -1 when they are no simple digit sequence, -2
//! when a digit makes the value smaller, clang's overflow test
[arch(at="ARCHITECTURE_PP.md#pp-line")]
def private line_number(text : array<uint8>; at, len : int) : int64 {
    var value = 0u
    for (i in range(at, at + len)) {
        let c = int(text[i])
        return -1l if (!is_number(c))
        let next = value * 10u + uint(c - '0')
        return -2l if (next < value)
        value = next
    }
    return len == 0 ? -1l : int64(value)
}

// the offset in `text[at .. at+len)` of its first byte that is no digit, where clang places a
// `#line` number's "simple digit sequence" error
def private first_non_digit(text : array<uint8>; at, len : int) : int {
    for (i in range(len)) {
        return i if (!is_number(int(text[at + i])))
    }
    return 0
}

// clang's warning for the `#line` or line marker (`marker`) number `text[at]...` read as `number`:
// one a 0 starts reads as decimal, which clang says; "" for none
def private line_number_warning(marker : bool; text : array<uint8>; at : int; number : int64) : string {
    return "" if (number <= 0l || text[at] != '0'u8)
    return "{marker ? "GNU line marker" : "#line"} directive interprets number as decimal, not octal"
}

//! the number the lexer's current token spells, as `line_number` reads it
def private current_number(pp : Preprocessor) : int64 => line_number(pp.lx.flex.bytes, pp.lx.flex.tok.start, pp.lx.flex.tok.len)

//! the number a held token of `pp.line` spells, as `line_number` reads it
def private held_number(pp : Preprocessor; i : int) : int64 => line_number(pp.line_text, pp.line[i].at, pp.line[i].len)

//! clang's error for a `#line` or line marker (`marker`) number of token kind `kind` that
//! `line_number` read as `number`: no number at all or one a digit made smaller asks for a positive
//! integer, any other a simple digit sequence
def private line_number_error(marker : bool; kind : int; number : int64) : string {
    if (kind != int(PpTok.PP_NUMBER) || number == -2l) {
        return "{marker ? "line marker" : "#line"} directive requires a positive integer argument"
    }
    return "{marker ? "GNU line marker" : "#line"} directive requires a simple digit sequence"
}

//! the diagnostic `what` at the held token `at`, `shift` bytes of its spelling past its first when it
//! stands at its own place (`pp_place_past`); one a macro's body wrote stays at the macro's use
def private diagnose_held_past(var pp : Preprocessor; severity : PpSeverity; at : PpHeld; shift : int; what : string) {
    var place = at
    if (shift > 0 && at.spelling.line == 0) {
        let moved = pp_place_past(pp.lx, PpPlace(file = at.file, offset = at.offset, line = at.line, col = at.col), shift)
        place.offset = moved.offset
        place.line = moved.line
        place.col = moved.col
    }
    diagnose_held(pp, severity, place, what)
}

//! the plain string literal `text[h.at ..]` of the held token `h` - a `#line` or line marker file
//! name, a `#pragma GCC error` message - appended to `out` as clang's string literal parser reads
//! it: each escape's value (`pp_read_escape`), a UCN's in UTF-8, every other byte as it is, and the
//! first byte that starts no UTF-8 character of each run between two escapes clang's warning, each
//! diagnostic at its byte (`diagnose_held_past`); false when clang's parser drops the literal
[arch(at="ARCHITECTURE_PP.md#pp-line")]
def private read_plain_string(var pp : Preprocessor; var out : array<uint8>; text : array<uint8>; h : PpHeld) : bool {
    let p = unsafe(addr(text[0]))
    let stop = h.at + h.len - 1
    var kept = true
    var run = h.at + 1
    var i = run
    var inscope diags : array<PpEscapeDiag>
    out |> reserve(length(out) + h.len)
    while (i <= stop) {
        if (i < stop && text[i] != '\\'u8) {
            i++
            continue
        }
        let bad = pp_first_invalid_utf8(p, run, i)
        if (bad < i) {
            diagnose_held_past(pp, PpSeverity.warning, h, bad - h.at, "illegal character encoding in string literal")
        }
        for (k in range(run, i)) {
            out |> push(text[k])
        }
        break if (i == stop)
        diags |> clear()
        let e = pp_read_escape(p, i, stop, 0xFFul, !kept, diags)
        for (d in diags) {
            diagnose_held_past(pp, d.error ? PpSeverity.error : PpSeverity.warning, h, d.at - h.at, d.what)
            kept &&= !d.drops
        }
        if (!e.ucn) {
            out |> push(uint8(e.value))
        } elif (!e.failed) {
            pp_put_utf8(out, uint(e.value))
        }
        i = e.next
        run = i
    }
    return kept
}

//! the presumed name `pp.name_scratch` holds (`read_plain_string`), an index of `pp.names` of its own
//! (`written_of`): looked up in place, a string made only for a name no directive has written before
def private scratch_name_id(var pp : Preprocessor) : int {
    let view = unsafe(reinterpret<string>(unsafe(addr(pp.name_scratch[0]))))
    let known = pp.written_of?[view] ?? -1
    return known if (known >= 0)
    let name = clone_string(view)
    pp.names |> push(name)
    pp.written_of |> insert(name, length(pp.names) - 1)
    return length(pp.names) - 1
}

//! clang's diagnostic for the `#line` or line marker (`marker`) number the lexer's current token
//! spells, read as `number`: the error of `line_number_error` for a negative one - a digit-sequence
//! one at the byte that is no digit - and else the warning of `line_number_warning`, if any
def private diagnose_number(var pp : Preprocessor; marker : bool; number : int64) {
    let ft & = unsafe(pp.lx.flex.tok)
    if (pp.lx.tok.kind != int(PpTok.PP_NUMBER) || number < 0l) {
        diagnose(pp, PpSeverity.error, line_number_error(marker, pp.lx.tok.kind, number))
        if (number == -1l && pp.lx.tok.kind == int(PpTok.PP_NUMBER)) {
            let shift = first_non_digit(pp.lx.flex.bytes, ft.start, ft.len)
            pp.diags[length(pp.diags) - 1].offset += shift
            pp.diags[length(pp.diags) - 1].col += shift
        }
        return
    }
    let warning = line_number_warning(marker, pp.lx.flex.bytes, ft.start, number)
    if (!empty(warning)) {
        diagnose(pp, PpSeverity.warning, warning)
    }
}

//! the number the held token `i` of `pp.line` spells, as `line_number` reads it, with the
//! diagnostics of `diagnose_number` in `#line`'s words at that token (`diagnose_held_past`)
def private held_number_checked(var pp : Preprocessor; i : int) : int64 {
    let h = pp.line[i]
    let number = h.kind == int(PpTok.PP_NUMBER) ? held_number(pp, i) : -1l
    if (h.kind != int(PpTok.PP_NUMBER) || number < 0l) {
        let shift = number == -1l && h.kind == int(PpTok.PP_NUMBER) ? first_non_digit(pp.line_text, h.at, h.len) : 0
        diagnose_held_past(pp, PpSeverity.error, h, shift, line_number_error(false, h.kind, number))
        return number
    }
    let warning = line_number_warning(false, pp.line_text, h.at, number)
    if (!empty(warning)) {
        diagnose_held(pp, PpSeverity.warning, h, warning)
    }
    return number
}

//! `#line N "name"`, and the line marker `# N "name" flags...` (`marker`, the number already read):
//! the next line reports line N, and of file `name` when one is given. A `#line` whose first token
//! names a macro reads its whole line expanded (`line_expanded`); otherwise the tokens after the
//! number are read expanded (`line_tail`), as clang reads both
[arch(at="ARCHITECTURE_PP.md#pp-line")]
def private do_line(var pp : Preprocessor; marker : bool) {
    if (!marker && !next_on_line(pp)) {
        diagnose_at(pp, PpSeverity.error, line_end_tok(pp), "#line directive requires a positive integer argument")
        return
    }
    let by_macro = pp.lx.tok.kind == int(PpTok.IDENTIFIER) && pp.expansion == null && pp_defined(pp, pp.lx.tok.sym)
    if (by_macro) {
        pp.unexpanded |> push(pp.emitted)
    }
    if (pp.lx.tok.kind == int(PpTok.IDENTIFIER) && pp.expansion != null) {
        read_line(pp, true)
        pp.expansion->expand_line(pp, false)
        line_expanded(pp)
        return
    }
    let number = current_number(pp)
    diagnose_number(pp, marker, number)
    if (pp.lx.tok.kind != int(PpTok.PP_NUMBER) || number < 0l) {
        pp.diags[length(pp.diags) - 1].undecided ||= by_macro
        skip_rest(pp)
        return
    }
    let seen = length(pp.diags)
    let undecided = line_tail(pp)
    line_operands(pp, marker, 0, number)
    for (k in range(seen, length(pp.diags))) {
        pp.diags[k].undecided ||= undecided
    }
}

//! the tokens of a `#line` or line marker line after its number into `pp.line`, macro-expanded as
//! clang reads them when an expansion is set; with none, true when one of them names a macro, the
//! line noted (`pp.unexpanded`) as one only the expansion reads as clang does
def private line_tail(var pp : Preprocessor) : bool {
    pp.line |> clear()
    pp.line_text |> clear()
    return false if (!next_on_line(pp))
    read_line(pp, true)
    if (pp.expansion != null) {
        pp.expansion->expand_line(pp, false)
        return false
    }
    for (h in pp.line) {
        if (h.kind == int(PpTok.IDENTIFIER) && pp_defined(pp, h.sym)) {
            pp.unexpanded |> push(pp.emitted)
            return true
        }
    }
    return false
}

//! the tokens of `pp.line` from `from` on macro-expanded, as a clang pragma handler lexes the tokens
//! after its name, those before kept as read; with no expansion set, true when one of them names a
//! macro, the line noted (`pp.unexpanded`) as one only the expansion reads as clang does
def private expand_line_tail(var pp : Preprocessor; from : int) : bool {
    if (pp.expansion == null) {
        for (k in range(from, length(pp.line))) {
            if (pp.line[k].kind == int(PpTok.IDENTIFIER) && pp_defined(pp, pp.line[k].sym)) {
                pp.unexpanded |> push(pp.emitted)
                return true
            }
        }
        return false
    }
    var head : array<PpHeld>
    var head_text : array<uint8>
    head |> reserve(from + length(pp.line))
    head_text |> reserve(length(pp.line_text))
    for (k in range(from)) {
        var h = pp.line[k]
        let at = length(head_text)
        for (i in range(h.at, h.at + h.len)) {
            head_text |> push(pp.line_text[i])
        }
        h.at = at
        head |> push(h)
    }
    pp.line |> erase(0, from)
    pp.expansion->expand_line(pp, false)
    let shift = length(head_text)
    for (h in pp.line) {
        h.at += shift
    }
    head_text |> push_from(pp.line_text)
    pp.line_text <- head_text
    head |> push_from(pp.line)
    pp.line <- head
    return false
}

//! `expand_line_tail` for the operands of a pragma whose line clang's -E prints unexpanded (`pack`,
//! `STDC FENV_ROUND`): every ledger entry a `_Pragma` among them makes is `unprinted`
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private expand_unprinted_operands(var pp : Preprocessor; from : int) : bool {
    return false if (pp.print_view)
    let outer = pp.in_unprinted_operands
    pp.in_unprinted_operands = true
    let left = expand_line_tail(pp, from)
    pp.in_unprinted_operands = outer
    return left
}

//! the operands of a `#line` or line marker (`marker`) from token `from` of `pp.line`, its number
//! `number` read: a plain string literal, the file name (`read_plain_string`), then a marker's flags
//! or, for `#line`, nothing more but clang's warning; the directive ignored with clang's error for
//! another token, a name clang's string parser drops, or a flag clang refuses
[arch(at="ARCHITECTURE_PP.md#pp-line")]
def private line_operands(var pp : Preprocessor; marker : bool; from : int; number : int64) {
    let n = length(pp.line)
    var name = -1
    if (from < n) {
        let h = pp.line[from]
        if (h.kind != int(PpTok.STRING_LITERAL) || pp.line_text[h.at] != '"'u8) {
            diagnose_held(pp, PpSeverity.error, h, "invalid filename for {marker ? "line marker" : "#line"} directive")
            return
        }
        pp.name_scratch |> clear()
        let kept = read_plain_string(pp, pp.name_scratch, pp.line_text, h)
        pp.name_scratch |> push(0u8)
        return if (!kept)
        let unnamed = length(pp.name_scratch) == 1
        name = scratch_name_id(pp)
        if (marker) {
            let left = marker_flags(pp, from + 1)
            return if (left == -2)
            name = unnamed && left >= 0 ? left : name
        } elif (from + 1 < n) {
            diagnose_held(pp, PpSeverity.warning, pp.line[from + 1], "extra tokens at end of #line directive")
        }
    }
    line_applied(pp, number, name)
}

//! a line marker's flags, tokens `from` on of `pp.line`, as clang reads them: 1 or 2, then 3, then
//! 4, each at most once, every one a `#line` number (`marker_flag`); 1 enters a presumed file and 2
//! leaves one this file entered. The name in force before the flag 1 a 2 leaves (`pp.marker_names`),
//! -1 when no 2 left one, and -2, the marker ignored with clang's error, for any other flag or a 2
//! with no file to leave
[arch(at="ARCHITECTURE_PP.md#pp-line")]
def private marker_flags(var pp : Preprocessor; from : int) : int {
    var last = 0
    var first = 0
    for (i in range(from, length(pp.line))) {
        let flag = marker_flag(pp, i)
        let empty_pop = flag == 2 && last == 0 && pp.state.markers == 0
        if (empty_pop) {
            diagnose_held(pp, PpSeverity.error, pp.line[i], "invalid line marker flag '2': cannot pop empty include stack")
        } elif (flag >= 0 && !flag_follows(last, flag)) {
            diagnose_held(pp, PpSeverity.error, pp.line[i], "invalid flag line marker directive")
        }
        return -2 if (empty_pop || !flag_follows(last, flag))
        first = last == 0 ? flag : first
        last = flag
    }
    system_switch(pp, pp.last_tok.line + 1, last >= 3)
    if (first == 1) {
        pp.state.markers++
        pp.marker_names |> push(pp.state.pname)
    } elif (first == 2) {
        pp.state.markers--
        let left = pp.marker_names[length(pp.marker_names) - 1]
        pp.marker_names |> pop()
        return left
    }
    return -1
}

// the line marker flag token `i` of `pp.line` spells, read as a `#line` number with its diagnostics
// in `#line`'s words (`held_number_checked`): -1 after its error, 0 - no flag - for a token that is
// no number or a number past 32 bits, the value else, 5 for any past 4
def private marker_flag(var pp : Preprocessor; i : int) : int {
    return 0 if (pp.line[i].kind != int(PpTok.PP_NUMBER) || held_number(pp, i) == -2l)
    let number = held_number_checked(pp, i)
    return number < 0l ? -1 : number > 4l ? 5 : int(number)
}

// whether clang takes the line marker flag `flag` after the flag `last`, 0 for none: 1 or 2 first,
// then 3, then 4
def private flag_follows(last, flag : int) : bool => (last == 0 && (flag == 1 || flag == 2)) || (last <= 2 && flag == 3) || (last == 3 && flag == 4)

//! the directive's end, where clang places what the line's end cut off: its eod token, the newline
//! past the last token read and the blanks and comments after it (`pp_line_end_place`)
def private line_end_tok(pp : Preprocessor) : PpToken {
    var place = pp.last_tok
    let end = pp_line_end_place(pp.lx, pp.last_tok)
    place.offset = end.offset
    place.line = end.line
    place.col = end.col
    return place
}

//! the held token `h` as a place for `diagnose_at`
def private held_place(h : PpHeld) : PpToken => PpToken(kind = h.kind, file = h.file, offset = h.offset, len = h.len, line = h.line, col = h.col, sym = h.sym)

//! a `#line` or line marker's presumed line `number` and name, -1 for none, in force from the line
//! after the directive
def private line_applied(var pp : Preprocessor; number : int64; name : int) {
    pp.marker_emitted = pp.emitted
    pp.state.line_delta = uint(number) - uint(pp.last_tok.line + 1)
    if (name >= 0) {
        pp.state.pname = name
    }
}

//! `#line` of the macro-expanded tokens in `pp.line`, the first of its line a macro's name: a number, its diagnostics at its token (`held_number_checked`, a macro's at its use), or just
//! past the line's last token when nothing is left; then its operands (`line_operands`)
[arch(at="ARCHITECTURE_PP.md#pp-line")]
def private line_expanded(var pp : Preprocessor) {
    if (empty(pp.line)) {
        diagnose_at(pp, PpSeverity.error, line_end_tok(pp), line_number_error(false, int(PpTok.EOF), -1l))
        return
    }
    let number = held_number_checked(pp, 0)
    return if (pp.line[0].kind != int(PpTok.PP_NUMBER) || number < 0l)
    line_operands(pp, false, 1, number)
}

// #pragma

//! the warning a malformed `#pragma pack` gets at token `i` of `pp.line`, the line's end past its
//! last token; false, the pragma ignored
def private pack_ignored(var pp : Preprocessor; i : int; what : string) : bool {
    diagnose_compile(pp, i < length(pp.line) ? pp.line[i] : line_end(pp), what)
    return false
}

//! clang's compile warning `what` at `at`, a pragma's token, which its `-E` does not raise
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private diagnose_compile(var pp : Preprocessor; at : PpHeld; what : string) {
    diagnose_compile_as(pp, PpSeverity.warning, at, what)
}

//! clang's compile diagnostic `what` of `severity` at `at`, a pragma's token, which its `-E` does not raise
def private diagnose_compile_as(var pp : Preprocessor; severity : PpSeverity; at : PpHeld; what : string) {
    return if (pp.print_view)
    let kept = length(pp.diags)
    diagnose_held(pp, severity, at, what)
    if (length(pp.diags) > kept) {
        pp.diags[kept].compile = true
    }
}

//! whether token `i` of `pp.line` is of `kind`
def private line_is(pp : Preprocessor; i : int; kind : PpTok) : bool => i < length(pp.line) && pp.line[i].kind == int(kind)

//! whether `pp.line` has a token `i`, the operands pulled up to it when they are read one at a time
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-operands")]
def private operand_at(var pp : Preprocessor; i : int) : bool {
    while (pp.pulling && length(pp.line) <= i && pp.expansion->operands_pull(pp)) {
        pass
    }
    return i < length(pp.line)
}

//! whether `pp.line` has a token `i`, the operands pulled up to it unexpanded when they are read one
//! at a time, as clang's `LexUnexpandedToken` reads them: a macro's expansion under way goes on, no
//! other starts
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-operands")]
def private raw_operand_at(var pp : Preprocessor; i : int) : bool {
    while (pp.pulling && length(pp.line) <= i && pp.expansion->operands_pull_raw(pp)) {
        pass
    }
    return i < length(pp.line)
}

//! whether operand `i` of `pp.line`, pulled when the operands are read one at a time, is of `kind`
def private operand_is(var pp : Preprocessor; i : int; kind : PpTok) : bool => operand_at(pp, i) && pp.line[i].kind == int(kind)

//! `read` over the operands of `pp.line` from `from` on as clang's compile reads them (the
//! expansion's `operands_pull`): one expanded token at a time, as far as `read` looks, the rest of
//! the line handed on or dropped as clang's handler leaves it (`operands_close`); false when they are
//! read otherwise - the print view, or no expansion
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-operands")]
def private pulled_operands(var pp : Preprocessor; from : int; read : block<() : void>) : bool {
    return false if (pp.print_view || pp.expansion == null)
    let eod = line_end(pp)
    pp.expansion->operands_open(pp, from)
    let outer = pp.pulling
    pp.pulling = true
    invoke(read)
    pp.pulling = outer
    pp.expansion->operands_close(pp, eod)
    return true
}

//! `pack(...)` of `pp.line` from token 1 into the pack ledger: an entry that acts when `pack_form`
//! reads it, an `ignored` one, the alignment kept, when it is malformed
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private read_pack(var pp : Preprocessor; at : PpToken) {
    var entry = PpPack(file = at.file, line = at.line, col = at.col, emitted = pp.emitted, action = PpPackAction.reset, unprinted = pp.in_unprinted_operands,
                       pname = pp.state.pname, pline = presumed_line(pp, at.line), annot_col = pp.pragma_operator ? at.col : pp.line[0].col)
    if (!pack_form(pp, entry)) {
        pp.packs |> push(PpPack(file = at.file, line = at.line, col = at.col, emitted = pp.emitted, action = PpPackAction.ignored, current = pp.pack_now,
                                unprinted = pp.in_unprinted_operands, ms_on = pp.ms_now))
        return
    }
    if (entry.action == PpPackAction.pop && entry.value != 0 && !empty(entry.tag)) {
        diagnose_compile(pp, pp.line[0], "specifying both a name and alignment to 'pop' is undefined")
    }
    if (entry.action == PpPackAction.pop && empty(pp.pack_stack)) {
        diagnose_compile(pp, pp.line[0], "#pragma pack(pop, ...) failed: stack empty")
    }
    apply_pack(pp, entry)
    if (entry.action == PpPackAction.show) {
        diagnose_compile(pp, pp.line[0], "value of #pragma pack(show) == {pp.pack_now != 0 ? pp.pack_now : PP_PACK_SHOWN_DEFAULT}")
    }
    pp.packs |> push(entry)
}

//! the action, alignment and tag of `pp.line`'s `pack(...)` into `entry`, read by clang's grammar:
//! `(` then `N`, `show`, or `push` or `pop` with `, N`, `, tag` or `, tag, N`, then `)`; false with
//! clang's warning when it is malformed
def private pack_form(var pp : Preprocessor; var entry : PpPack) : bool {
    let missing_paren = "missing ')' after '#pragma pack' - ignoring"
    let malformed = "expected integer or identifier in '#pragma pack' - ignored"
    return pack_ignored(pp, 1, "missing '(' after '#pragma pack' - ignoring") if (!operand_is(pp, 1, PpTok.LPAREN))
    var i = 2
    if (operand_is(pp, i, PpTok.PP_NUMBER)) {
        entry.action = PpPackAction.set
        entry.value = int(held_number(pp, i))
        i++
    } elif (operand_is(pp, i, PpTok.IDENTIFIER)) {
        let sym = pp.line[i].sym
        return pack_ignored(pp, i, "unknown action for '#pragma pack' - ignored") if (sym != pp.sym_push && sym != pp.sym_pop && sym != pp.sym_show)
        entry.action = sym == pp.sym_push ? PpPackAction.push : sym == pp.sym_pop ? PpPackAction.pop : PpPackAction.show
        i++
        if (sym != pp.sym_show && operand_is(pp, i, PpTok.COMMA)) {
            i++
            if (operand_is(pp, i, PpTok.IDENTIFIER)) {
                entry.tag = held_spelling(pp.line[i], pp.line_text)
                i++
                if (operand_is(pp, i, PpTok.COMMA)) {
                    i++
                    return pack_ignored(pp, i, malformed) if (!operand_is(pp, i, PpTok.PP_NUMBER))
                    entry.value = int(held_number(pp, i))
                    i++
                }
            } elif (operand_is(pp, i, PpTok.PP_NUMBER)) {
                entry.value = int(held_number(pp, i))
                i++
            } else {
                return pack_ignored(pp, i, malformed)
            }
        }
    }
    return pack_ignored(pp, i, missing_paren) if (!operand_is(pp, i, PpTok.RPAREN))
    return pack_ignored(pp, i + 1, "extra tokens at end of '#pragma pack' - ignored") if (operand_at(pp, i + 1))
    if (entry.value != 0 && entry.value != 1 && entry.value != 2 && entry.value != 4 && entry.value != 8 && entry.value != 16) {
        return pack_ignored(pp, 0, "expected #pragma pack parameter to be '1', '2', '4', '8', or '16'")
    }
    return true
}

//! the alignment `entry` leaves in force, as clang keeps its pack stack
def private apply_pack(var pp : Preprocessor; var entry : PpPack) {
    if (entry.action == PpPackAction.set) {
        pp.pack_now = entry.value
    } elif (entry.action == PpPackAction.reset) {
        pp.pack_now = 0
    } elif (entry.action == PpPackAction.push) {
        pp.pack_stack |> push(PpPackSlot(tag = entry.tag, current = pp.pack_now, pushed = held_diagnostic(pp, PpSeverity.warning, pp.line[0], "")))
        if (entry.value != 0 || entry.align) {
            pp.pack_now = entry.value
        }
    } elif (entry.action == PpPackAction.pop) {
        var k = length(pp.pack_stack) - 1
        while (k >= 0 && !empty(entry.tag) && pp.pack_stack[k].tag != entry.tag) {
            k--
        }
        if (k >= 0) {
            pp.pack_now = pp.pack_stack[k].current
            pp.pack_stack |> resize(k)
        }
        if (entry.value != 0) {
            pp.pack_now = entry.value
        }
    }
    entry.current = pp.pack_now
    entry.ms_on = pp.ms_now
}

//! the values `#pragma align=` takes
let private PP_ALIGN_VALUES = fixed_array<string>("packed", "natural", "native", "power", "reset", "mac68k")

//! `#pragma align=<value>` of `pp.line` from token 1, or `#pragma options align=<value>` from token
//! 2 (`options`), into the pack ledger, as clang's handler reads it macro-expanded and its Sema
//! applies it: `packed` pushes 1, `natural`, `native` and `power` push the default, `reset` pops
//! (the default again with an empty stack and an alignment set, else clang's warning); `mac68k` is
//! clang's error on this target; a malformed form clang's warning, no entry
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private read_align(var pp : Preprocessor; at : PpToken; after_options : bool) {
    let o = after_options ? 1 : 0
    let name = after_options ? "'#pragma options align'" : "'#pragma align'"
    let short_name = after_options ? "'#pragma options'" : "'#pragma align'"
    var what = ""
    var i = 1 + o
    if (after_options && !(operand_is(pp, 1, PpTok.IDENTIFIER) && pp.line[1].sym == pp.sym_align)) {
        what = "expected 'align' following '#pragma options' - ignored"
        i = 1
    } elif (!operand_is(pp, 1 + o, PpTok.ASSIGN)) {
        what = "expected '=' following {name} - ignored"
    } elif (!operand_is(pp, 2 + o, PpTok.IDENTIFIER)) {
        what = "expected identifier in {short_name} - ignored"
        i = 2 + o
    } elif (find_index(PP_ALIGN_VALUES, pp_name(pp, pp.line[2 + o].sym)) < 0) {
        what = "invalid alignment option in {name} - ignored"
        i = 2 + o
    } elif (operand_at(pp, 3 + o)) {
        what = "extra tokens at end of {short_name} - ignored"
        i = 3 + o
    }
    if (!empty(what)) {
        pack_ignored(pp, i, what)
        return
    }
    let value = pp_name(pp, pp.line[2 + o].sym)
    if (value == "mac68k") {
        if (!pp.print_view) {
            diagnose_held(pp, PpSeverity.error, pp.line[0], "mac68k alignment pragma is not supported on this target")
        }
        return
    }
    var entry = PpPack(file = at.file, line = at.line, col = at.col, emitted = pp.emitted, action = PpPackAction.push, value = value == "packed" ? 1 : 0,
                       unprinted = pp.in_unprinted_operands, pname = pp.state.pname, pline = presumed_line(pp, at.line),
                       annot_col = pp.pragma_operator ? at.col : pp.line[0].col, align = true)
    if (value == "reset") {
        if (empty(pp.pack_stack) && pp.pack_now == 0) {
            diagnose_compile(pp, pp.line[0], "#pragma options align=reset failed: stack empty")
            return
        }
        entry.action = empty(pp.pack_stack) ? PpPackAction.reset : PpPackAction.pop
    }
    apply_pack(pp, entry)
    pp.packs |> push(entry)
}

//! `#pragma ms_struct` of `pp.line` from token 1 into the pack ledger, as clang's handler reads it
//! macro-expanded: `on` puts the record layout's `ms_struct` in force, `off` and `reset` take it
//! away; any other form is clang's warning and no entry
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private read_ms_struct(var pp : Preprocessor; at : PpToken) {
    let word = operand_is(pp, 1, PpTok.IDENTIFIER) ? pp_name(pp, pp.line[1].sym) : ""
    if (word != "on" && word != "off" && word != "reset") {
        pack_ignored(pp, 1, "incorrect use of '#pragma ms_struct on|off' - ignored")
        return
    }
    if (operand_at(pp, 2)) {
        pack_ignored(pp, 2, "extra tokens at end of '#pragma ms_struct' - ignored")
        return
    }
    pp.ms_now = word == "on"
    pp.packs |> push(PpPack(file = at.file, line = at.line, col = at.col, emitted = pp.emitted, action = PpPackAction.ms_struct, current = pp.pack_now,
                            unprinted = pp.in_unprinted_operands, pname = pp.state.pname, pline = presumed_line(pp, at.line),
                            annot_col = pp.pragma_operator ? at.col : pp.line[0].col, ms_on = pp.ms_now))
}

//! `push_macro("NAME")` or `pop_macro("NAME")` of `pp.line`: the definition of `NAME` saved, or
//! the last one saved made current again (none: undefined; a builtin name: the builtin again, as
//! clang saves a builtin's definition); false when malformed
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private push_pop_macro(var pp : Preprocessor) : bool {
    return false if (!operand_is(pp, 1, PpTok.LPAREN) || !operand_is(pp, 2, PpTok.STRING_LITERAL) || !operand_is(pp, 3, PpTok.RPAREN))
    let spelled = held_spelling(pp.line[2], pp.line_text)
    return false if (first_character(spelled) != '"')
    let sym = intern_text(pp, slice(spelled, 1, length(spelled) - 1))
    if (pp.line[0].sym == pp.sym_push_macro) {
        let builtin = pp.expansion != null && pp.expansion->is_builtin(pp, sym)
        let current = pp.macro_of?[sym] ?? (builtin ? -3 : -1)
        pp.pushed_macros[sym] |> push(current)
        return true
    }
    var saved = -2
    get(pp.pushed_macros, sym) $(var stack) {
        if (!empty(stack)) {
            saved = stack[length(stack) - 1]
            stack |> pop()
        }
    }
    if (saved == -2) {
        let name = pp_printable_text(pp_name(pp, sym))
        diagnose_held(pp, PpSeverity.warning, pp.line[0], "pragma pop_macro could not pop '{name}', no matching push_macro")
        return true
    }
    if (saved < 0) {
        pp.macro_of |> erase(sym)
    } else {
        pp.macro_of[sym] = saved
    }
    if (saved == -3) {
        pp.expansion->restore_builtin(sym)
    }
    return true
}

// the message of a `#error` or `#warning` line of text `line`: past its leading spaces, as clang's
def private message_text(line : string) : string {
    var from = 0
    peek_data(line) $(chars) {
        while (from < length(chars) && chars[from] == ' 'u8) {
            from++
        }
    }
    return pp_printable_text(slice(line, from))
}

def private do_pragma(var pp : Preprocessor; at : PpToken) {
    read_raw_line(pp)
    pp_pragma_line(pp, at)
}

//! `#pragma GCC poison` (or `clang poison`) of the names after `poison`, as clang does it: a later
//! use of each is an error; a token that is no name is an error and ends the list, and poisoning a
//! defined macro warns
[arch(at="ARCHITECTURE_PP.md#pp-poison")]
def private poison(var pp : Preprocessor) {
    for (i in range(2, length(pp.line))) {
        let h = pp.line[i]
        if (h.kind != int(PpTok.IDENTIFIER)) {
            diagnose_held(pp, PpSeverity.error, h, "can only poison identifier tokens")
            return
        }
        continue if (key_exists(pp.poisoned, h.sym) || h.sym == pp.sym_va_args || h.sym == pp.sym_va_opt)
        if (pp_is_defined(pp, h.sym)) {
            diagnose_held(pp, PpSeverity.warning, h, "poisoning existing macro")
        }
        pp.poisoned |> insert(h.sym, true)
    }
}

//! the place just past the last token of `pp.line`, where clang places what the line's end cut off;
//! a `_Pragma` operand's tokens all stand at the operator, its end too
def private line_end(pp : Preprocessor) : PpHeld {
    var h = pp.line[length(pp.line) - 1]
    return h if (pp.pragma_operator)
    let place = pp_line_end_place(pp.lx, pp.last_tok)
    h.offset = place.offset
    h.line = place.line
    h.col = place.col
    h.spelling = PpPlace()
    return h
}

// whether `pp.line[i]` is a plain string literal, the one kind clang's pragma message takes
def private plain_string(pp : Preprocessor; i : int) : bool => line_is(pp, i, PpTok.STRING_LITERAL) && pp.line_text[pp.line[i].at] == '"'u8

//! `#pragma GCC error` and `#pragma GCC warning` (operands from `from` 2), `#pragma message` (1, a
//! warning): an error or a warning whose text is the value of the plain string literals after it,
//! macro-expanded (`expand_line_tail`, or pulled as clang's compile reads them, `pulled_operands`), read
//! (`read_plain_string`) and joined, as clang prints it (`pp_printable_name`), parenthesized or not -
//! none when clang's string parser drops one; any other form is clang's error at clang's token. True
//! when the line is left to PP.3
[arch(at="ARCHITECTURE_PP.md#pp-poison")]
def private pragma_message(var pp : Preprocessor; from : int) : bool {
    let pulled = pulled_operands(pp, from) {
        message_operands(pp, from)
    }
    return false if (pulled)
    return true if (expand_line_tail(pp, from))
    message_operands(pp, from)
    return false
}

//! the operands from `from` on of `#pragma GCC error` or `GCC warning` (`from` 2), or of `#pragma
//! message` (1, a warning), read as `pragma_message` says
def private message_operands(var pp : Preprocessor; from : int) {
    let is_error = from == 2 && pp.line[1].sym == pp.sym_error
    let kind = from == 1 ? "message" : is_error ? "error" : "warning"
    let malformed = "pragma {kind} requires parenthesized string"
    var i = from
    let paren = operand_is(pp, i, PpTok.LPAREN)
    if (paren) {
        i++
    }
    if (!operand_at(pp, i) || !plain_string(pp, i)) {
        if (!paren) {
            diagnose_held(pp, PpSeverity.error, pp.line[from - 1], malformed)
        } else {
            diagnose_held(pp, PpSeverity.error, i < length(pp.line) ? pp.line[i] : line_end(pp), "expected string literal in pragma {kind}")
        }
        return
    }
    var text : array<uint8>
    var kept = true
    while (operand_at(pp, i) && plain_string(pp, i)) {
        kept = read_plain_string(pp, text, pp.line_text, pp.line[i]) && kept
        i++
    }
    return if (!kept)
    if (paren && !operand_is(pp, i, PpTok.RPAREN)) {
        diagnose_held(pp, PpSeverity.error, i < length(pp.line) ? pp.line[i] : line_end(pp), malformed)
        return
    }
    if (paren) {
        i++
    }
    if (operand_at(pp, i)) {
        diagnose_held(pp, PpSeverity.error, pp.line[i], malformed)
        return
    }
    let shown = !empty(text) ? pp_printable_name(unsafe(addr(text[0])), 0, length(text)) : ""
    diagnose_held(pp, is_error ? PpSeverity.error : PpSeverity.warning, pp.line[from - 1], shown)
}

//! The pragma whose tokens after `pragma` are `pp.line`, at `at`: `#pragma`'s, or `_Pragma`'s
//! destringized operand (C11 6.10.9).
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def pp_pragma_line(var pp : Preprocessor; at : PpToken) {
    let n = length(pp.line)
    let gcc = n >= 2 && pp.line[0].sym == pp.sym_gcc
    if (n >= 2 && (gcc || pp.line[0].sym == pp.sym_clang) && pp.line[1].sym == pp.sym_poison) {
        poison(pp)
        return
    }
    for (h in pp.line) {
        continue if (h.kind != int(PpTok.IDENTIFIER))
        if (key_exists(pp.poisoned, h.sym)) {
            diagnose_held(pp, PpSeverity.error, h, "attempt to use a poisoned identifier")
        } elif (!empty(pp_va_name_warning(pp, h.sym))) {
            diagnose_held(pp, PpSeverity.warning, h, pp_va_name_warning(pp, h.sym))
        }
    }
    if (gcc && (pp.line[1].sym == pp.sym_error || pp.line[1].sym == pp.sym_warning)) {
        pragma_message(pp, 2)
        return
    }
    if (gcc && pp.line[1].sym == pp.sym_dependency) {
        dependency(pp)
    }
    if (n >= 1 && pp.line[0].sym == pp.sym_once) {
        if (n > 1) {
            diagnose_held(pp, PpSeverity.warning, pp.line[1], "extra tokens at end of #pragma once directive")
        }
        if (empty(pp.frames)) {
            diagnose_held(pp, PpSeverity.warning, pp.line[0], "#pragma once in main file")
        }
        pp.files[pp.state.file].once = true
        return
    }
    if (n >= 1 && (pp.line[0].sym == pp.sym_push_macro || pp.line[0].sym == pp.sym_pop_macro)) {
        let pulled = pulled_operands(pp, 1) {
            macro_pragma(pp)
        }
        return if (pulled || expand_line_tail(pp, 1))
        macro_pragma(pp)
        return
    }
    if (n >= 2 && (gcc || pp.line[0].sym == pp.sym_clang) && pp.line[1].sym == pp.sym_system_header) {
        if (empty(pp.frames)) {
            diagnose_held(pp, PpSeverity.warning, pp.line[1], "#pragma system_header ignored in main file")
        } else {
            system_switch(pp, at.line, true)
            pp.marker_emitted = pp.emitted
        }
        if (n > 2) {
            diagnose_held(pp, PpSeverity.warning, pp.line[2], "extra tokens at end of #pragma directive")
        }
    }
    let refused = n >= 2 && pp.line[0].sym == pp.sym_clang && clang_command(pp)
    return if (layout_pragma(pp, at))
    let kept = length(pp.pragmas)
    ledger_pragma(pp, at)
    if (refused && length(pp.pragmas) > kept) {
        pp.pragmas[kept].refused = true
    }
    if (length(pp.pragmas) > kept && !pp.print_view) {
        parser_operands(pp, at, kept)
    }
}

//! the operands of the ledger pragma `pp.pragmas[kept]` of `pp.line` at `at` that clang's parser reads, read as
//! clang's compile reads them: a loop hint's (`loop_hint`), a `clang fp` or `float_control` one's (`fp_pragma`)
def private parser_operands(var pp : Preprocessor; at : PpToken; kept : int) {
    let from = loop_hint_operands(pp)
    if (from > 0) {
        let pulled = pulled_operands(pp, from) {
            loop_hint(pp, at, from, pp.pragmas[kept])
        }
        if (!pulled) {
            loop_hint(pp, at, from, pp.pragmas[kept])
        }
    }
    let fp_from = fp_operands(pp)
    if (fp_from > 0) {
        let pulled = pulled_operands(pp, fp_from) {
            fp_pragma(pp, fp_from, kept)
        }
        if (!pulled) {
            fp_pragma(pp, fp_from, kept)
        }
    }
}

//! where a loop hint's operands start in `pp.line` (after `clang loop`, `GCC unroll`, `unroll`,
//! `nounroll`, `unroll_and_jam`, `nounroll_and_jam`), 0 for another pragma
def private loop_hint_operands(var pp : Preprocessor) : int {
    let word = line_word(pp, 0)
    return 2 if ((word == "GCC" && line_word(pp, 1) == "unroll") || (word == "clang" && line_word(pp, 1) == "loop"))
    return 1 if (word == "unroll" || word == "nounroll" || word == "unroll_and_jam" || word == "nounroll_and_jam")
    return 0
}

//! the section flags clang's `#pragma clang section` gives kind `kind` (read 1, write 2, zero-init 4,
//! execute 8), 0 for no kind
//! the `clang __debug` commands Dumper A refuses whatever follows them (`clang_debug`)
let private DEBUG_REFUSED <- { "crash", "parser_crash", "llvm_fatal_error", "overflow_stack", "diag_mapping", "sloc_usage", "captured" }

def private section_kind_flags(kind : string) : int {
    return 7 if (kind == "bss")
    return 3 if (kind == "data")
    return 1 if (kind == "rodata" || kind == "relro")
    return 9 if (kind == "text")
    return 0
}

//! `#pragma clang section` of `pp.line` read as clang's compile reads it: `kind = "name"` pairs, the
//! first kind and every `=` macro-expanded, each name's plain string literals concatenated and read
//! unexpanded with the token after them, the next pair's kind; the first malformed pair is clang's error at its token and
//! ends the line, and a name given flags other than those an earlier pair gave it is clang's section
//! type conflict at its kind
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-section")]
def private clang_section(var pp : Preprocessor) {
    var i = 2
    while (operand_at(pp, i)) {
        let kind = line_is(pp, i, PpTok.IDENTIFIER) ? pp_name(pp, pp.line[i].sym) : ""
        let flags = section_kind_flags(kind)
        if (flags == 0) {
            diagnose_compile_as(pp, PpSeverity.error, pp.line[i], "expected one of [bss|data|rodata|text|relro] section kind in '#pragma clang section'")
            return
        }
        if (!operand_is(pp, i + 1, PpTok.ASSIGN)) {
            diagnose_compile_as(pp, PpSeverity.error, i + 1 < length(pp.line) ? pp.line[i + 1] : line_end(pp), "expected '=' following '#pragma clang section {kind}'")
            return
        }
        var j = i + 2
        if (!raw_operand_at(pp, j) || !plain_string(pp, j)) {
            diagnose_compile_as(pp, PpSeverity.error, j < length(pp.line) ? pp.line[j] : line_end(pp), "expected string literal in pragma clang section")
            return
        }
        var inscope text : array<uint8>
        while (raw_operand_at(pp, j) && plain_string(pp, j)) {
            read_plain_string(pp, text, pp.line_text, pp.line[j])
            j++
        }
        let name = string(text)
        pp.clang_sections |> push((emitted = pp.emitted, kind = kind, name = name))
        if (!empty(name)) {
            let known = pp.section_flags?[name] ?? flags
            if (known != flags) {
                diagnose_compile_as(pp, PpSeverity.error, pp.line[i], "this causes a section type conflict with a prior #pragma section")
            } else {
                pp.section_flags[name] = flags
            }
        }
        i = j
    }
}

//! `#pragma clang section`, `assume_nonnull`, `__debug` or `module` of `pp.line`, its operands read as
//! clang reads them; true for a command Dumper A refuses
def private clang_command(var pp : Preprocessor) : bool {
    let word = line_word(pp, 1)
    if (word == "section") {
        let pulled = pulled_operands(pp, 2) {
            clang_section(pp)
        }
        if (!pulled) {
            clang_section(pp)
        }
    } elif (word == "assume_nonnull") {
        assume_nonnull(pp)
    }
    return word == "__debug" ? clang_debug(pp) : word == "module" ? clang_module(pp) : false
}

//! the token `i` of `pp.line`, or the line's end past it, where clang places a diagnostic of it
def private line_at(pp : Preprocessor; i : int) : PpHeld => i < length(pp.line) ? pp.line[i] : line_end(pp)

//! `#pragma clang assume_nonnull begin` or `end` of `pp.line`, its word read unexpanded as clang's
//! preprocessor reads it, in both views: a `begin` inside one, an `end` outside one and any other
//! word are clang's errors, a token after the word its warning; the region a `begin` opens is closed
//! by its `end`, an `#include` (`nonnull_include`) or the end of its file (`nonnull_file_end`), and
//! changes no value a program computes
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-nonnull")]
def private assume_nonnull(var pp : Preprocessor) {
    let word = line_is(pp, 2, PpTok.IDENTIFIER) ? pp_name(pp, pp.line[2].sym) : ""
    if (word != "begin" && word != "end") {
        diagnose_held(pp, PpSeverity.error, line_at(pp, 2), "expected 'begin' or 'end'")
        return
    }
    if (length(pp.line) > 3) {
        diagnose_held(pp, PpSeverity.warning, pp.line[3], "extra tokens at end of #pragma directive")
    }
    if (word == "begin" && pp.nonnull_on) {
        diagnose_held(pp, PpSeverity.error, pp.line[1], "already inside '#pragma clang assume_nonnull'")
    } elif (word == "end" && !pp.nonnull_on) {
        diagnose_held(pp, PpSeverity.error, pp.line[1], "not currently inside '#pragma clang assume_nonnull'")
    }
    pp.nonnull_on = word == "begin"
    pp.nonnull_at = pp.line[1]
}

//! an `#include` at `hash` inside `#pragma clang assume_nonnull`: clang's error there, whether the
//! file is found or not, and the region closed
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-nonnull")]
def private nonnull_include(var pp : Preprocessor; hash : PpToken) {
    if (pp.nonnull_on) {
        diagnose_at(pp, PpSeverity.error, hash, "cannot #include files inside '#pragma clang assume_nonnull'")
        pp.nonnull_on = false
    }
}

//! the end of a file inside `#pragma clang assume_nonnull`: clang's error at the `begin`'s pragma
//! name, and the region closed
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-nonnull")]
def private nonnull_file_end(var pp : Preprocessor) {
    if (pp.nonnull_on) {
        diagnose_held(pp, PpSeverity.error, pp.nonnull_at, "'#pragma clang assume_nonnull' was not ended within this file")
        pp.nonnull_on = false
    }
}

//! `#pragma clang __debug <command>` of `pp.line`, its command and operand read unexpanded as clang's
//! preprocessor reads them; true for a command Dumper A refuses: one that crashes, hangs or stops
//! clang (`crash`, `parser_crash`, `llvm_fatal_error`, `overflow_stack`), one whose output on clang's
//! streams Dumper A refuses (`dump` and `macro` with an operand, `diag_mapping`, `sloc_usage`), and
//! `captured`, a statement Dumper A refuses. The rest are clang's warnings (an error for
//! `module_map` with no name) and change nothing; `llvm_unreachable` and `assert` do nothing in a
//! release clang.
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-debug")]
def private clang_debug(var pp : Preprocessor) : bool {
    if (!line_is(pp, 2, PpTok.IDENTIFIER)) {
        diagnose_held(pp, PpSeverity.warning, line_at(pp, 2), "missing debug command")
        return false
    }
    let command = pp_name(pp, pp.line[2].sym)
    let operand = length(pp.line) > 3
    if (command == "llvm_unreachable" || command == "assert") {
        return false
    } elif (command == "dump" || command == "macro" || command == "module_lookup") {
        return true if (operand && command != "module_lookup")
        if (operand) {
            let name = line_word(pp, 3)
            diagnose_held(pp, PpSeverity.warning, pp.line[3], "unable to find module '{name}'")
        } elif (command == "dump") {
            diagnose_compile_as(pp, PpSeverity.warning, line_end(pp), "missing argument to debug command 'dump'")
        } else {
            diagnose_held(pp, PpSeverity.warning, line_end(pp), "missing argument to debug command '{command}'")
        }
        return false
    } elif (command == "module_map") {
        if (!line_is(pp, 3, PpTok.IDENTIFIER)) {
            diagnose_held(pp, PpSeverity.error, line_at(pp, 3), "expected module name")
        } else {
            let name = line_word(pp, 3)
            diagnose_held(pp, PpSeverity.warning, pp.line[3], "unknown module '{name}'")
        }
        return false
    }
    return true if (key_exists(DEBUG_REFUSED, command))
    diagnose_held(pp, PpSeverity.warning, pp.line[2], "unexpected debug command '{command}'")
    return false
}

//! `#pragma clang module <word>` of `pp.line`, its words read unexpanded as clang's preprocessor reads
//! them, in both views, with no module map and no `-fmodules`, as Dumper A runs clang: `begin` is
//! clang's error that `-fmodule-name` names no module, `end` its error of no matching `begin`,
//! `import` and `load` its fatal error of a module not found, each name missing "expected module
//! name"; true for `build`, which clang refuses as it compiles no module without `-fmodules` and
//! Dumper A refuses; `endbuild`, any other word and none change nothing
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-module")]
def private clang_module(var pp : Preprocessor) : bool {
    let word = line_is(pp, 2, PpTok.IDENTIFIER) ? pp_name(pp, pp.line[2].sym) : ""
    if (word == "build") {
        return true
    } elif (word == "end") {
        if (length(pp.line) > 3) {
            diagnose_held(pp, PpSeverity.warning, pp.line[3], "extra tokens at end of #pragma directive")
        }
        diagnose_held(pp, PpSeverity.error, pp.line[2], "no matching '#pragma clang module begin' for this '#pragma clang module end'")
    } elif (word == "begin" || word == "import" || word == "load") {
        if (!line_is(pp, 3, PpTok.IDENTIFIER)) {
            diagnose_held(pp, PpSeverity.error, line_at(pp, 3), "expected module name")
            return false
        }
        let name = line_word(pp, 3)
        if (word != "begin") {
            diagnose_held(pp, PpSeverity.fatal, pp.line[3], "module '{name}' not found")
        } else {
            let sub = line_is(pp, 4, PpTok.PERIOD) ? "submodule of this module" : "this module"
            diagnose_held(pp, PpSeverity.error, pp.line[3], "must specify '-fmodule-name='{name}'' to enter {sub}")
        }
    }
    return false
}

def private read_layout_pragma(var pp : Preprocessor; at : PpToken) {
    let sym = pp.line[0].sym
    if (sym == pp.sym_ms_struct) {
        read_ms_struct(pp, at)
    } else {
        read_align(pp, at, sym == pp.sym_options)
    }
}

//! `#pragma align=`, `#pragma options`, `#pragma ms_struct` (their lines ledger entries too) or `#pragma pack` of
//! `pp.line` at `at` into the pack ledger, its operands read as clang's compile reads them; false
//! for another pragma
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private layout_pragma(var pp : Preprocessor; at : PpToken) : bool {
    return false if (empty(pp.line))
    let sym = pp.line[0].sym
    if (sym == pp.sym_align || sym == pp.sym_options || sym == pp.sym_ms_struct) {
        ledger_pragma(pp, at)
        return true if (pp.print_view)
        let pulled = pulled_operands(pp, 1) {
            read_layout_pragma(pp, at)
        }
        if (!pulled) {
            read_layout_pragma(pp, at)
        }
        return true
    }
    return false if (pp.line[0].sym != pp.sym_pack)
    let pulled = pulled_operands(pp, 1) {
        read_pack(pp, at)
    }
    if (!pulled && !expand_unprinted_operands(pp, 1)) {
        read_pack(pp, at)
    }
    return true
}

//! the spelling of token `i` of `pp.line`, a name's as it reads past splices; "" past its end
def private line_word(var pp : Preprocessor; i : int) : string {
    return "" if (i >= length(pp.line))
    return line_is(pp, i, PpTok.IDENTIFIER) ? pp_name(pp, pp.line[i].sym) : held_spelling(pp.line[i], pp.line_text)
}

//! the pragma of `pp.line` at `at` into the pragma ledger: a `message`'s operands macro-expanded
//! first, as clang's `-E` prints them; a diagnostic pragma that does not act makes no entry
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private ledger_pragma(var pp : Preprocessor; at : PpToken) {
    if (line_is(pp, 0, PpTok.IDENTIFIER) && pp_name(pp, pp.line[0].sym) == "message") {
        return if (pragma_message(pp, 1))
    }
    var text = held_text(pp.line, pp.line_text)
    var fp : PpFpPragma
    let scoped_col = check_ledger_operands(pp, text, fp)
    return if (scoped_col < 0)
    let head = line_word(pp, 0)
    let head2 = length(pp.line) > 1 ? "{head} {line_word(pp, 1)}" : head
    pp.pragmas |> push(PpPragma(file = at.file, line = at.line, col = at.col, pname = pp.state.pname, pline = presumed_line(pp, at.line),
                                emitted = pp.emitted, text = text, head = head, head2 = head2, unprinted = pp.in_unprinted_operands, scoped_col = scoped_col,
                                fp = fp))
}

//! `push_macro` or `pop_macro` of `pp.line` done, malformed clang's error at its name
def private macro_pragma(var pp : Preprocessor) {
    if (!push_pop_macro(pp)) {
        let kind = pp_name(pp, pp.line[0].sym)
        diagnose_held(pp, PpSeverity.error, pp.line[0], "pragma {kind} requires a parenthesized string")
    }
}

//! the operands of a ledger pragma clang checks: `clang diagnostic` and `GCC diagnostic`, and `STDC`;
//! the `scoped_col` of the pragma (`stdc_operands`, which sets `fp`), -1 for a diagnostic pragma that does not act,
//! which clang's -E prints no line of and the ledger keeps no entry of; `text` the line clang's -E
//! prints for a diagnostic pragma that acts
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-diagnostic")]
def private check_ledger_operands(var pp : Preprocessor; var text : string&; var fp : PpFpPragma&) : int {
    let n = length(pp.line)
    if (n >= 2 && (pp.line[0].sym == pp.sym_gcc || pp.line[0].sym == pp.sym_clang) && pp.line[1].sym == pp.sym_diagnostic) {
        text = diagnostic_operands(pp)
        return empty(text) ? -1 : 0
    } elif (n >= 1 && pp.line[0].sym == pp.sym_stdc) {
        return stdc_operands(pp, fp)
    }
    return 0
}

//! the switches `#pragma STDC FP_CONTRACT`, `FENV_ACCESS` and `CX_LIMITED_RANGE` read
let private PP_STDC_SWITCHES = fixed_array<string>("FP_CONTRACT", "FENV_ACCESS", "CX_LIMITED_RANGE")

//! the values a `#pragma STDC` switch takes
let private PP_STDC_SWITCH_VALUES = fixed_array<string>("ON", "OFF", "DEFAULT")

//! the rounding modes `#pragma STDC FENV_ROUND` reads
let private PP_STDC_ROUNDING <- { "FE_TOWARDZERO" => PpFpRound.toward_zero, "FE_TONEAREST" => PpFpRound.to_nearest, "FE_UPWARD" => PpFpRound.upward,
                                  "FE_DOWNWARD" => PpFpRound.downward, "FE_TONEARESTFROMZERO" => PpFpRound.to_nearest_from_zero, "FE_DYNAMIC" => PpFpRound.dynamic }

//! whether token `i` of `pp.line` is a name `names` holds
def private line_names_one_of(var pp : Preprocessor; i : int; names) : bool {
    return false if (!line_is(pp, i, PpTok.IDENTIFIER))
    let name = pp_name(pp, pp.line[i].sym)
    for (k in names) {
        return true if (k == name)
    }
    return false
}

//! the operands of `#pragma STDC` in `pp.line` checked as clang's compile reads them, each malformed
//! form its warning at its token (`-E` gives none): a switch's `ON`, `OFF` or `DEFAULT` unexpanded,
//! `FENV_ROUND`'s mode macro-expanded and unsupported once read; the pragma stays a ledger entry.
//! The column clang's placement error names when the pragma is well-formed - a switch's name, the
//! end of a `FENV_ROUND`'s line -, 0 when clang ignores it; the option it sets into `fp`
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-stdc")]
def private stdc_operands(var pp : Preprocessor; var fp : PpFpPragma&) : int {
    let n = length(pp.line)
    if (line_names_one_of(pp, 1, PP_STDC_SWITCHES)) {
        if (!line_names_one_of(pp, 2, PP_STDC_SWITCH_VALUES)) {
            diagnose_compile(pp, n > 2 ? pp.line[2] : line_end(pp), "expected 'ON' or 'OFF' or 'DEFAULT' in pragma")
            return 0
        } elif (n > 3) {
            diagnose_compile(pp, pp.line[3], "expected end of directive in pragma")
            pulled_operands(pp, n) {
                pp.expansion->operands_hand_on()
            }
        }
        stdc_switch(pp, fp)
        return pp.line[1].col
    }
    if (!line_is(pp, 1, PpTok.IDENTIFIER) || pp_name(pp, pp.line[1].sym) != "FENV_ROUND") {
        diagnose_compile(pp, n > 1 ? pp.line[1] : line_end(pp), "unknown pragma in STDC namespace")
        return 0
    }
    var col = 0
    let pulled = pulled_operands(pp, 2) {
        col = fenv_round_mode(pp, fp)
    }
    return col if (pulled)
    return 0 if (expand_unprinted_operands(pp, 2))
    return fenv_round_mode(pp, fp)
}

//! the option a well-formed `#pragma STDC` switch of `pp.line` sets into `fp`, `DEFAULT` C's default
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp")]
def private stdc_switch(var pp : Preprocessor; var fp : PpFpPragma&) {
    let value = line_word(pp, 2)
    let on = value == "ON" ? PpFpSwitch.on : PpFpSwitch.off
    let name = line_word(pp, 1)
    if (name == "FP_CONTRACT") {
        fp.contract = value == "OFF" ? PpFpContract.off : PpFpContract.on
    } elif (name == "FENV_ACCESS") {
        fp.fenv_access = on
    } else {
        fp.cx_limited_range = on
    }
}

//! the mode of `#pragma STDC FENV_ROUND` in `pp.line` checked as `stdc_operands` says, into `fp`; the column of
//! the line's end when it is read, 0 when clang ignores the pragma
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-stdc")]
def private fenv_round_mode(var pp : Preprocessor; var fp : PpFpPragma&) : int {
    if (!operand_is(pp, 2, PpTok.IDENTIFIER)) {
        diagnose_compile(pp, length(pp.line) > 2 ? pp.line[2] : line_end(pp), "expected identifier in '#pragma FENV_ROUND' - ignored")
    } elif (!key_exists(PP_STDC_ROUNDING, line_word(pp, 2))) {
        diagnose_compile(pp, pp.line[2], "invalid or unsupported rounding mode in '#pragma STDC FENV_ROUND' - ignored")
    } elif (operand_at(pp, 3)) {
        diagnose_compile(pp, pp.line[3], "extra tokens at end of '#pragma STDC FENV_ROUND' - ignored")
    } else {
        let end = line_end(pp)
        diagnose_compile(pp, end, "pragma STDC FENV_ROUND is not supported")
        fp.round = PP_STDC_ROUNDING?[line_word(pp, 2)] ?? PpFpRound.unset
        return end.col
    }
    return 0
}

//! clang's remark groups, the ones `-R<group>` names (clang 22); `everything` is known to `-W` and `-R` alike
let private PP_REMARK_GROUPS = fixed_array<string>("module-build", "module-import", "module-include-translation", "module-lock", "module-map",
                                                   "module-validation", "pass", "pass-analysis", "pass-missed", "remark-backend-plugin",
                                                   "round-trip-cc1-args", "sanitize-address", "search-path-usage", "sloc-usage")

//! the operands of `#pragma clang diagnostic` or `GCC diagnostic` in `pp.line`, unexpanded, checked
//! as clang's handler reads them: the push count kept, each malformed form clang's warning (no string
//! literal its error) at clang's token; the text clang's -E prints of a pragma that acts, empty for
//! one that does not
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-diagnostic")]
def private diagnostic_operands(var pp : Preprocessor) : string {
    let n = length(pp.line)
    let unexpected = "unexpected token in pragma diagnostic"
    if (!line_is(pp, 2, PpTok.IDENTIFIER) || !is_diagnostic_action(pp, pp.line[2].sym)) {
        let at = line_is(pp, 2, PpTok.IDENTIFIER) ? 3 : 2
        diagnose_held(pp, PpSeverity.warning, n > at ? pp.line[at] : line_end(pp),
                      "pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop'")
        return ""
    }
    let action = pp.line[2].sym
    let head = "{pp_name(pp, pp.line[0].sym)} diagnostic {pp_name(pp, action)}"
    if (action == pp.sym_push || action == pp.sym_pop) {
        var acts = true
        if (action == pp.sym_push) {
            pp.diagnostic_pushes++
        } elif (pp.diagnostic_pushes > 0) {
            pp.diagnostic_pushes--
        } else {
            diagnose_held(pp, PpSeverity.warning, n > 3 ? pp.line[3] : line_end(pp), "pragma diagnostic pop could not pop, no matching push")
            acts = false
        }
        if (n > 3) {
            diagnose_held(pp, PpSeverity.warning, pp.line[3], unexpected)
        }
        return acts ? head : ""
    }
    if (!plain_string(pp, 3)) {
        diagnose_held(pp, PpSeverity.error, n > 3 ? pp.line[3] : line_end(pp), "expected string literal in pragma diagnostic")
        return ""
    }
    var name : array<uint8>
    var i = 3
    while (plain_string(pp, i)) {
        read_plain_string(pp, name, pp.line_text, pp.line[i])
        i++
    }
    if (i < n) {
        diagnose_held(pp, PpSeverity.warning, pp.line[i], unexpected)
        return ""
    }
    let option = !empty(name) ? pp_printable_name(unsafe(addr(name[0])), 0, length(name)) : ""
    if (length(name) < 3 || name[0] != '-'u8 || name[1] != 'W'u8 && name[1] != 'R'u8) {
        diagnose_held(pp, PpSeverity.warning, pp.line[3], "pragma diagnostic expected option name (e.g. \"-Wundef\")")
        return ""
    }
    if (find_index(name, 0u8) >= 0 || !known_warning_group(pp, string(name))) {
        diagnose_held(pp, PpSeverity.warning, pp.line[3], "unknown warning group '{option}', ignored")
        return ""
    }
    return "{head} \"{option}\""
}

//! whether `sym` names an action of `#pragma clang diagnostic`
def private is_diagnostic_action(pp : Preprocessor; sym : int) : bool =>
    sym == pp.sym_push || sym == pp.sym_pop || sym == pp.sym_ignored || sym == pp.sym_warning || sym == pp.sym_error || sym == pp.sym_fatal

//! whether clang knows the group `option` (`-W<group>` or `-R<group>`) names: a `-W` group the
//! dialect's `__has_warning` answers 1 for, a remark group, or `everything`
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-diagnostic")]
def private known_warning_group(pp : Preprocessor; option : string) : bool {
    let group = slice(option, 2)
    return true if (group == "everything")
    if (starts_with(option, "-W")) {
        return (pp.eval.features.answers?["__has_warning {option}"] ?? 0l) != 0l
    }
    for (r in PP_REMARK_GROUPS) {
        return true if (r == group)
    }
    return false
}

//! `#pragma GCC dependency` checks its file as clang does, the ledger keeping the line: no
//! `"name"` or `<name>` after it is clang's error at the token in its place or just past the line,
//! an empty name clang's error, and a file the include search does not find its fatal error, as for
//! `#include`, each at the name; the file's time is not compared, as the file provider has none
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private dependency(var pp : Preprocessor) {
    let n = length(pp.line)
    var last = 2
    if (n > 2 && pp.line[2].kind == int(PpTok.LESS)) {
        while (last < n && pp.line[last].kind != int(PpTok.GREATER)) {
            last++
        }
    }
    let quoted = n > 2 && pp.line[2].kind == int(PpTok.STRING_LITERAL) && pp.line_text[pp.line[2].at] == '"'u8
    if (!quoted && (n <= 2 || pp.line[2].kind != int(PpTok.LESS) || last == n)) {
        diagnose_held(pp, PpSeverity.error, n > 2 ? pp.line[2] : line_end(pp), "expected \"FILENAME\" or <FILENAME>")
        return
    }
    let spelled = line_header_name(pp, 2, last)
    let name = slice(spelled, 1, length(spelled) - 1)
    var tried : array<string>
    if (empty(name)) {
        diagnose_held(pp, PpSeverity.error, pp.line[2], "empty filename")
    } elif (empty(search_file(pp, name, !quoted, 0, tried)._0)) {
        diagnose_held(pp, PpSeverity.fatal, pp.line[2], "'{pp_printable_text(name)}' file not found")
        pp.fatal = true
    }
}

//! `#ident "text"` and its `#sccs` spelling: a pragma ledger entry, which clang's `-E` prints as an
//! `#ident` line; anything but a plain or wide string literal is an error
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private do_ident(var pp : Preprocessor; at : PpToken) {
    let has = next_on_line(pp)
    let spelled = has ? pp_spelling(pp.lx) : ""
    if (!has || pp.lx.tok.kind != int(PpTok.STRING_LITERAL) || (!starts_with(spelled, "\"") && !starts_with(spelled, "L\""))) {
        diagnose_at(pp, PpSeverity.error, has ? pp.lx.tok : line_end_tok(pp), "invalid #ident directive")
        skip_rest(pp)
        return
    }
    extra_tokens(pp, "ident")
    pp.pragmas |> push(PpPragma(file = at.file, line = at.line, col = at.col, pname = pp.state.pname, pline = presumed_line(pp, at.line),
                                emitted = pp.emitted, ident = true, text = spelled))
}

// Directives

//! the directive whose `#` is the current token; in a skipped group only the conditionals count
[arch(at="ARCHITECTURE_PP.md#pp-directives")]
def private directive(var pp : Preprocessor) {
    pp.directives_read++
    let skipped = skipping(pp)
    pp.last_tok = pp.lx.tok
    let hash = pp.lx.tok
    return if (!next_on_line(pp))
    let at = pp.lx.tok
    let d = pp.lx.tok.kind == int(PpTok.IDENTIFIER) ? pp.directive_of?[pp.lx.tok.sym] ?? PpDirective.unknown : PpDirective.unknown
    if (skipped) {
        if (d == PpDirective.hash_if || d == PpDirective.ifdef || d == PpDirective.ifndef) {
            push_cond(pp, 0, at, false)
            skip_rest(pp)
        } elif (d == PpDirective.hash_elif || d == PpDirective.hash_elifdef || d == PpDirective.hash_elifndef) {
            do_elif(pp, at, d)
        } elif (d == PpDirective.hash_else) {
            do_else(pp, at)
        } elif (d == PpDirective.endif) {
            do_endif(pp, at)
        } else {
            skip_rest(pp)
        }
        return
    }
    if (d != PpDirective.hash_if && d != PpDirective.ifndef && d != PpDirective.endif && d != PpDirective.hash_elif
            && d != PpDirective.hash_elifdef && d != PpDirective.hash_elifndef && d != PpDirective.hash_else) {
        guard_touched(pp)
    }
    if (pp.in_macro_args > 0 && (d == PpDirective.hash_include || d == PpDirective.hash_include_next || d == PpDirective.hash_import
            || d == PpDirective.pragma || d == PpDirective.embed)) {
        diagnose_at(pp, PpSeverity.error, at, "embedding a #{pp_name(pp, at.sym)} directive within macro arguments is not supported")
        skip_rest(pp)
        return
    }
    active_directive(pp, hash, at, d)
}

def private active_directive(var pp : Preprocessor; hash, at : PpToken; d : PpDirective) {
    if (d == PpDirective.define) {
        do_define(pp)
    } elif (d == PpDirective.undef) {
        do_undef(pp)
    } elif (d == PpDirective.hash_include || d == PpDirective.hash_include_next || d == PpDirective.hash_import) {
        nonnull_include(pp, hash)
        do_include(pp, at, d)
    } elif (d == PpDirective.hash_if) {
        do_if(pp, at)
    } elif (d == PpDirective.ifdef || d == PpDirective.ifndef) {
        do_ifdef(pp, at, d == PpDirective.ifndef)
    } elif (d == PpDirective.hash_elif || d == PpDirective.hash_elifdef || d == PpDirective.hash_elifndef) {
        do_elif(pp, at, d)
    } elif (d == PpDirective.hash_else) {
        do_else(pp, at)
    } elif (d == PpDirective.endif) {
        do_endif(pp, at)
    } elif (d == PpDirective.line) {
        do_line(pp, false)
    } elif (d == PpDirective.error || d == PpDirective.warning) {
        diagnose_at(pp, d == PpDirective.error ? PpSeverity.error : PpSeverity.warning, at, message_text(pp_rest_of_line(pp.lx)), true)
    } elif (d == PpDirective.pragma) {
        pp.pragma_hash_col = hash.col
        do_pragma(pp, at)
    } elif (d == PpDirective.ident) {
        do_ident(pp, at)
    } elif (d == PpDirective.embed) {
        do_embed(pp, hash, at)
    } elif (pp.lx.tok.kind == int(PpTok.PP_NUMBER)) {
        do_line(pp, true)
    } else {
        diagnose_at(pp, PpSeverity.error, at, "invalid preprocessing directive")
        skip_rest(pp)
    }
}

//! the end of the file being read: its open conditionals reported, its include guard recorded, the
//! file that included it resumed; false at the end of the translation unit, each pack push still
//! open warned there
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas")]
def private end_file(var pp : Preprocessor) : bool {
    while (length(pp.conds) > pp.state.cond_base) {
        let c = pp.conds[length(pp.conds) - 1]
        pp.diags |> push(PpDiagnostic(severity = PpSeverity.error, file = c.file, line = c.line, col = c.col, pname = pp.state.pname,
                                      pline = presumed_line(pp, c.line), what = "unterminated conditional directive",
                                      raised = pp_reader_place(pp.lx)))
        pp.conds |> pop()
    }
    nonnull_file_end(pp)
    if (pp.state.guard == GuardState.closed) {
        pp.files[pp.state.file].guard = pp.state.guard_sym
    }
    if (empty(pp.frames)) {
        for (k in range(length(pp.pack_stack))) {
            raise_pack_warning(pp, pp.pack_stack[length(pp.pack_stack) - 1 - k].pushed, "unterminated '#pragma pack (push, ...)' at end of file")
        }
        pp.pack_stack |> clear()
        return false
    }
    pop_file(pp)
    return true
}

//! Read the next token of the translation unit into `pp.tok`: the expansion's next token when one
//! is set (`pp.expansion`), else the directive layer's; false at its end.
def pp_next_token(var pp : Preprocessor) : bool {
    let got = pp.expansion != null ? pp.expansion->next_token(pp) : pp_next_directive_token(pp)
    if (got) {
        pp.emitted++
        fp_eval_scope(pp)
    }
    return got
}

//! the braces of the token just handed out counted, and the `#pragma clang fp eval_method` scopes the
//! last `}` closed ended now, one token after it, as clang's compound statement restores its state once
//! the token after its `}` is read
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp")]
def private fp_eval_scope(var pp : Preprocessor) {
    if (pp.fp_eval_closing) {
        pp.fp_eval_closing = false
        while (!empty(pp.fp_eval_scopes) && pp.fp_eval_scopes[length(pp.fp_eval_scopes) - 1] > pp.brace_depth) {
            pp.fp_eval_scopes |> pop()
        }
    }
    if (pp.tok.tok.kind == int(PpTok.LBRACE)) {
        pp.brace_depth++
    } elif (pp.tok.tok.kind == int(PpTok.RBRACE) && pp.brace_depth > 0) {
        pp.brace_depth--
        pp.fp_eval_closing = true
    }
}

//! Read the next token of the directive layer into `pp.tok`, every directive done and every
//! skipped group left out, no macro expanded; false at its end.
[arch(at="ARCHITECTURE_PP.md#pp-directives")]
def pp_next_directive_token(var pp : Preprocessor) : bool {
    while (!pp.fatal) {
        if (pp.embedded_next < length(pp.embedded)) {
            pp.tok = pp.embedded[pp.embedded_next]
            pp.embedded_next++
            pp.layer_tokens++
            if (pp.state.guard != GuardState.inside) {
                pp.state.guard = GuardState.none
            }
            return true
        }
        if (!fetch(pp)) {
            return false if (!end_file(pp))
            continue
        }
        if (pp.lx.tok.kind == int(PpTok.HASH) && pp.lx.tok.at_bol) {
            directive(pp)
            continue
        }
        continue if (skipping(pp))
        if (pp.state.guard != GuardState.inside) {
            pp.state.guard = GuardState.none
        }
        pp.tok = PpOutToken(tok = pp.lx.tok, pline = presumed_line(pp, pp.lx.tok.line), pname = pp.state.pname, call = -1,
                            spelled = PpSpelled.source, buffer = pp.state.buffer, at = pp.lx.flex.tok.start, len = pp.lx.flex.tok.len)
        pp.layer_tokens++
        return true
    }
    return false
}

//! where the operands of `#pragma clang fp` (2) or `#pragma float_control` (1) start in `pp.line`, 0 for another pragma
def private fp_operands(var pp : Preprocessor) : int {
    let word = line_word(pp, 0)
    return 2 if (word == "clang" && line_word(pp, 1) == "fp")
    return 1 if (word == "float_control")
    return 0
}

//! `#pragma clang fp` or `#pragma float_control` of `pp.line`, its operands from `from`, read as clang's
//! handler reads them into its ledger entry `pp.pragmas[kept]`: well-formed, the options it sets and the column of the annotation clang's
//! parser takes it as - the pragma's name, a `_Pragma`'s operator -; malformed, clang's error or warning and no
//! annotation
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp")]
def private fp_pragma(var pp : Preprocessor; from, kept : int) {
    var fp : PpFpPragma
    let read = from == 2 ? clang_fp_options(pp, from, fp) : float_control_operands(pp, from, fp)
    return if (!read)
    pp.pragmas[kept].fp = fp
    pp.pragmas[kept].scoped_col = pp.line[from - 1].col
    if (fp.eval_method != PpFpEval.unset) {
        pp.fp_eval_scopes |> push(pp.brace_depth)
    }
}

//! whether operand `i` of `pp.line` is a name clang's lexer hands its pragma handlers as an identifier: no keyword
def private fp_name_at(var pp : Preprocessor; i : int) : bool => operand_is(pp, i, PpTok.IDENTIFIER) && !key_exists(pp.c_keywords, pp.line[i].sym)

//! clang's compile error `what` at operand `i` of `pp.line`, or at its end when it has none
def private fp_error(var pp : Preprocessor; i : int; what : string) {
    diagnose_compile_as(pp, PpSeverity.error, operand_at(pp, i) ? pp.line[i] : line_end(pp), what)
}

//! the `#pragma clang fp` options, each with the values it takes and how clang's error lists them (`PragmaFPKind` order)
let private PP_FP_OPTIONS <- { "contract" => ("fast on off", "'fast' or 'on' or 'off'"), "reassociate" => ("on off", "'on' or 'off'"),
                               "reciprocal" => ("on off", "'on' or 'off'"), "exceptions" => ("ignore maytrap strict", "'ignore', 'maytrap' or 'strict'"),
                               "eval_method" => ("source double extended", "'source', 'double' or 'extended'") }

//! the options of `#pragma clang fp` in `pp.line` from `from` into `fp` as clang's `PragmaFPHandler` reads them,
//! macro-expanded: names each with one value in parentheses, a later value of a name over an earlier one; false
//! after clang's error at the first malformed one, or its warning at a token after them, which no name is
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp")]
def private clang_fp_options(var pp : Preprocessor; from : int; var fp : PpFpPragma&) : bool {
    let expected = "expected 'contract', 'reassociate', 'reciprocal', or 'exceptions'"
    if (!fp_name_at(pp, from)) {
        fp_error(pp, from, "missing option; {expected}")
        return false
    }
    var i = from
    while (fp_name_at(pp, i)) {
        let option = line_word(pp, i)
        if (!key_exists(PP_FP_OPTIONS, option)) {
            fp_error(pp, i, "invalid option '{option}'; {expected}")
            return false
        } elif (!operand_is(pp, i + 1, PpTok.LPAREN)) {
            fp_error(pp, i + 1, "expected '('")
            return false
        }
        let value = operand_at(pp, i + 2) ? line_word(pp, i + 2) : "\n"
        let named = fp_name_at(pp, i + 2) || (option == "eval_method" && value == "double")
        let values = PP_FP_OPTIONS?[option] ?? ("", "")
        if (!named || find(" {values._0} ", " {value} ") < 0) {
            fp_error(pp, i + 2, "unexpected argument '{value}' to '#pragma clang fp {option}'; expected {values._1}")
            return false
        } elif (!operand_is(pp, i + 3, PpTok.RPAREN)) {
            fp_error(pp, i + 3, "expected ')'")
            return false
        }
        set_fp_option(fp, option, value)
        i += 4
    }
    if (operand_at(pp, i)) {
        diagnose_compile(pp, pp.line[i], "extra tokens at end of '#pragma clang fp' - ignored")
        return false
    }
    return true
}

// option `option` of `#pragma clang fp` set to `value`, one `PP_FP_OPTIONS` gives it, in `fp`
def private set_fp_option(var fp : PpFpPragma&; option, value : string) {
    let on = value == "on" ? PpFpSwitch.on : PpFpSwitch.off
    if (option == "contract") {
        fp.contract = value == "fast" ? PpFpContract.fast : value == "on" ? PpFpContract.on : PpFpContract.off
    } elif (option == "reassociate") {
        fp.reassociate = on
    } elif (option == "reciprocal") {
        fp.reciprocal = on
    } elif (option == "exceptions") {
        fp.exceptions = value == "strict" ? PpFpExceptions.strict : value == "maytrap" ? PpFpExceptions.maytrap : PpFpExceptions.ignore
    } else {
        fp.eval_method = value == "double" ? PpFpEval.as_double : value == "extended" ? PpFpEval.extended : PpFpEval.source
    }
}

//! the operands of `#pragma float_control` in `pp.line` from `from` into `fp` as clang's
//! `PragmaFloatControlHandler` reads them, macro-expanded: `(push)`, `(pop)`, or `(precise|except)` with `, on`,
//! `, off` or `, push` after it and `, push` after `on` or `off`; false after clang's error at the first
//! malformed token, or its warning at a token after the `)`
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-fp")]
def private float_control_operands(var pp : Preprocessor; from : int; var fp : PpFpPragma&) : bool {
    let malformed = "pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"
    if (!operand_is(pp, from, PpTok.LPAREN)) {
        diagnose_compile_as(pp, PpSeverity.error, pp.line[from - 1], "expected '('")
        return false
    } elif (!fp_name_at(pp, from + 1)) {
        fp_error(pp, from + 1, malformed)
        return false
    }
    let kind = line_word(pp, from + 1)
    var i = from + 2
    fp.control_on = true
    if (kind == "push" || kind == "pop") {
        fp.control = kind == "push" ? PpFloatControl.push : PpFloatControl.pop
    } elif (kind == "precise" || kind == "except") {
        fp.control = kind == "precise" ? PpFloatControl.precise : PpFloatControl.except
        if (operand_is(pp, i, PpTok.COMMA)) {
            let value = fp_name_at(pp, i + 1) ? line_word(pp, i + 1) : ""
            if (value != "on" && value != "off" && value != "push") {
                fp_error(pp, i + 1, malformed)
                return false
            }
            fp.control_on = value != "off"
            fp.control_push = value == "push"
            i += 2
            if (operand_is(pp, i, PpTok.COMMA)) {
                if (!fp_name_at(pp, i + 1) || line_word(pp, i + 1) != "push") {
                    fp_error(pp, i + 1, malformed)
                    return false
                }
                fp.control_push = true
                i += 2
            }
        }
    } else {
        fp_error(pp, i, malformed)
        return false
    }
    if (!operand_is(pp, i, PpTok.RPAREN)) {
        fp_error(pp, i, malformed)
        return false
    } elif (operand_at(pp, i + 1)) {
        diagnose_compile(pp, pp.line[i + 1], "extra tokens at end of '#pragma float_control' - ignored")
        return false
    }
    return true
}

//! the clang loop options: each one's category, and whether it takes a count
let private LOOP_OPTIONS <- {"vectorize" => ("vectorize", false), "vectorize_width" => ("vectorize", true), "interleave" => ("interleave", false),
                             "interleave_count" => ("interleave", true), "unroll" => ("unroll", false), "unroll_count" => ("unroll", true),
                             "pipeline" => ("pipeline", false), "pipeline_initiation_interval" => ("pipeline", true),
                             "vectorize_predicate" => ("vectorize_predicate", false), "distribute" => ("distribute", false)}

let private LOOP_EXPECTED = "expected vectorize, vectorize_width, interleave, interleave_count, unroll, unroll_count, pipeline, pipeline_initiation_interval, vectorize_predicate, or distribute"

//! the loop hint `pr` of `pp.line` at `at`, read as clang's handlers read it: `clang loop` options,
//! `unroll`, `GCC unroll` and `unroll_and_jam` with or without a count, `nounroll` and
//! `nounroll_and_jam` alone; a malformed form clang's error, or its warning and the pragma ignored, at
//! clang's token and no hint; a count is an integer literal read here, or a constant expression whose
//! tokens clang's parser reads (`hint_value`)
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-loop-hints")]
def private loop_hint(var pp : Preprocessor; at : PpToken; from : int; var pr : PpPragma) {
    let word = line_word(pp, 0)
    let gcc = word == "GCC"
    let loop = word == "clang"
    let name_col = pp.pragma_operator ? at.col : pp.line[from - 1].col
    var opts : array<PpLoopOption>
    var err : LoopError
    let read = loop ? loop_options(pp, from, name_col, opts, err) : unroll_option(pp, gcc ? "unroll" : word, from, name_col, opts, err)
    if (read == LoopRead.hint) {
        pr.hint = gcc ? "unroll" : loop ? "clang loop" : word
        pr.hint_col = pp.pragma_operator ? at.col : pp.pragma_hash_col
        pr.hint_first = length(pp.loop_options)
        pr.hint_count = length(opts)
        pp.loop_options |> push_from(opts)
        pr.hint_error = err.text
        pr.hint_error_col = pp.pragma_operator ? at.col : err.col
    }
}

//! what reading a loop hint's operands gave: a hint, or nothing (clang's error or warning raised)
enum private LoopRead {
    hint
    none
}

//! the first error clang's parser gives a loop hint's operands, and its column
struct private LoopError {
    text : string
    col : int
}

// `text` at `h` into `err` when it holds none yet
def private loop_error(var err : LoopError; h : PpHeld; text : string) {
    if (empty(err.text)) {
        err = LoopError(text = text, col = h.col)
    }
}

//! the C type clang gives integer literal `num`: its suffix's, widened as C's table widens a value
//! that does not fit, an octal, hex or binary one through the unsigned types too
def private literal_type(num : PpNumber) : string {
    let long_name = num.longs == 2 ? "long long" : "long"
    let fits_int = num.longs == 0 && num.value <= (num.unsigned ? 0xFFFFFFFFul : 0x7FFFFFFFul)
    if (fits_int) {
        return num.unsigned || num.value > 0x7FFFFFFFul ? "unsigned int" : "int"
    } elif (num.longs == 0 && num.radix != 10 && num.value <= 0xFFFFFFFFul) {
        return "unsigned int"
    }
    let signed_fits = !num.unsigned && num.value <= 0x7FFFFFFFFFFFFFFFul
    return signed_fits ? long_name : "unsigned {long_name}"
}

//! `value` in decimal, as clang prints an unsigned 64-bit count
def private decimal_u64(value : uint64) : string => value / 10ul == 0ul ? "{int64(value)}" : "{int64(value / 10ul)}{int64(value % 10ul)}"

//! the type name clang's loop-hint error gives a floating literal `num`
def private floating_type(num : PpNumber) : string {
    let base = num.float_kind == 'f' ? "float" : num.float_kind == 'l' ? "long double" : num.float_kind == 'q' ? "__float128" : num.float_kind == 16 ? "_Float16" : "double"
    return num.imaginary ? "_Complex {base}" : base
}

//! a count of a loop hint at `pp.line[i]`, an integer literal (read by `pp_number_read`, as the C
//! reader reads one) with a `-` before it when `negative`: clang's error into `err` for a literal
//! clang's lexer rejects, one of no integer type, a negative value, 0 when `allow_zero` is unset, or
//! one past `INT_MAX`
def private loop_count(var pp : Preprocessor; i : int; negative, allow_zero : bool; var err : LoopError) : int64 {
    let h = pp.line[i]
    let num = pp_number_read(unsafe(addr(pp.line_text[h.at])), h.len, pp.eval.target.ms_extensions)
    let place = negative ? pp.line[i - 1] : h
    if (!empty(num.error)) {
        var at = h
        at.col += num.at
        loop_error(err, at, num.error)
    } elif (num.size_t) {
        loop_error(err, h, "'size_t' suffix for literals is a C++23 feature")
    } elif (num.too_large) {
        loop_error(err, h, "integer literal is too large to be represented in any integer type")
    } elif (num.floating || num.imaginary) {
        let type_name = num.floating ? floating_type(num) : "_Complex {literal_type(num)}"
        loop_error(err, place, "invalid argument of type '{type_name}'; expected an integer type")
    } elif (negative && num.value != 0ul) {
        loop_error(err, place, "invalid value '-{decimal_u64(num.value)}'; must be positive")
    } elif (num.value == 0ul && !allow_zero) {
        loop_error(err, place, "invalid value '0'; must be positive")
    } elif (num.value > 2147483647ul) {
        loop_error(err, place, "value '{decimal_u64(num.value)}' is too large")
    }
    if (num.bit_int && empty(num.error)) {
        diagnose_compile(pp, h, "'_BitInt' suffix for literals is a C23 extension")
    }
    let value = int64(num.value & 0x7FFFFFFFul)
    return negative ? -value : value
}

//! `unroll`, `nounroll`, `unroll_and_jam` or `nounroll_and_jam` (`name`) with its operands from `from`
def private unroll_option(var pp : Preprocessor; name : string; from, col : int; var opts : array<PpLoopOption>; var err : LoopError) : LoopRead {
    let category = name == "unroll" || name == "nounroll" ? "unroll" : "unroll_and_jam"
    if (!operand_at(pp, from)) {
        opts |> push(PpLoopOption(category = category, disable = starts_with(name, "no"), shown = "#pragma {name}", col = col))
        return LoopRead.hint
    }
    if (starts_with(name, "no")) {
        diagnose_compile(pp, pp.line[from], "extra tokens at end of '#pragma {name}' - ignored")
        return LoopRead.none
    }
    let paren = operand_is(pp, from, PpTok.LPAREN)
    let first = paren ? from + 1 : from
    let stop = value_end(pp, first, paren)
    if (paren && !operand_is(pp, stop, PpTok.RPAREN)) {
        diagnose_compile_as(pp, PpSeverity.error, line_end(pp), "expected ')'")
        return LoopRead.none
    }
    let end = paren ? stop + 1 : stop
    if (operand_at(pp, end)) {
        diagnose_compile(pp, pp.line[end], "extra tokens at end of '#pragma {name}' - ignored")
        return LoopRead.none
    }
    var o = PpLoopOption(category = category, col = col, allow_zero = true, by_value = true)
    hint_value(pp, first, stop, end, "#pragma {name}", o, err)
    opts |> push(o)
    return LoopRead.hint
}

//! where a loop hint's value from `first` ends, as clang's `ParseLoopHintValue` reads it: at the `)`
//! closing the one before it when `paren`, else at the line's end; parentheses nest
def private value_end(var pp : Preprocessor; first : int; paren : bool) : int {
    var depth = paren ? 1 : 0
    var i = first
    while (operand_at(pp, i)) {
        if (pp.line[i].kind == int(PpTok.LPAREN)) {
            depth++
        } elif (pp.line[i].kind == int(PpTok.RPAREN)) {
            depth--
            break if (paren && depth == 0)
        }
        i++
    }
    return i
}

//! count option `o` shown as `shown` with its value `pp.line[first..stop)`: none clang's missing-argument
//! error at the end, an integer literal (with a `-` before it) read here (`loop_count`), any other
//! tokens handed to clang's parser as a constant expression (`pp.hint_tokens`); the end is where clang
//! places the value's end, operand `after` (past a `)` the token after it), else the line's end
def private hint_value(var pp : Preprocessor; first, stop, after : int; shown : string; var o : PpLoopOption; var err : LoopError) {
    let end = operand_at(pp, after) ? pp.line[after] : line_end(pp)
    let negative = operand_is(pp, first, PpTok.MINUS)
    let literal = negative ? first + 1 : first
    let unroll = starts_with(shown, "#pragma")
    o.numeric = true
    if (first == stop) {
        loop_error(err, end, "missing argument; expected an integer value")
        o.shown = shown
    } elif (literal + 1 == stop && operand_is(pp, literal, PpTok.PP_NUMBER)) {
        let value = loop_count(pp, literal, negative, o.allow_zero, err)
        let text = held_spelling(pp.line[literal], pp.line_text)
        o.numeric = !unroll || value > 1l
        o.disable = !o.numeric
        o.shown = o.numeric ? "{shown}({text})" : shown
        o.by_value = false
    } else {
        var text : array<uint8>
        var toks : array<PpOutToken>
        let buffer = length(pp.buffer_data)
        embed_soup(pp, int2(first, stop), buffer, text, toks)
        toks |> push(PpOutToken(tok = PpToken(kind = int(PpTok.EOF), file = end.file, offset = end.offset, line = end.line, col = end.col, sym = -1),
                                pline = presumed_line(pp, end.line), pname = pp.state.pname, call = -1, spelled = PpSpelled.source, buffer = buffer))
        o.expr_first = length(pp.hint_tokens)
        o.expr_count = stop - first
        o.expr_text = expression_text(pp, first, stop)
        o.shown = shown
        pp.closed |> emplace(text)
        var kept & = unsafe(pp.closed[length(pp.closed) - 1])
        pp.buffer_data |> push(unsafe(addr(kept[0])))
        pp.hint_tokens |> push_from(toks)
    }
}

//! the tokens `pp.line[first..stop)` as clang's printer spells an expression: a blank around a binary
//! operator and after a `,`, none inside parentheses or after a unary one
def private expression_text(pp : Preprocessor; first, stop : int) : string {
    return build_string() $(var w) {
        var operand_before = false
        for (i in range(first, stop)) {
            let h = pp.line[i]
            let k = h.kind
            let spelled = held_spelling(h, pp.line_text)
            let operand = k == int(PpTok.IDENTIFIER) || k == int(PpTok.PP_NUMBER) || k == int(PpTok.CHAR_CONSTANT) || k == int(PpTok.STRING_LITERAL) || k == int(PpTok.RPAREN)
            let binary = operand_before && !operand && k != int(PpTok.LPAREN) && k != int(PpTok.RPAREN)
            if (binary) {
                w |> write(k == int(PpTok.COMMA) ? ", " : " {spelled} ")
            } else {
                w |> write(spelled)
            }
            operand_before = operand
        }
    }
}

//! the states a clang loop option takes, as its error lists them
def private loop_states(option : string) : string {
    return "'enable', 'full' or 'disable'" if (option == "unroll")
    return "'enable' or 'disable'" if (option == "distribute")
    return "'disable'" if (option == "pipeline")
    return "'enable', 'assume_safety' or 'disable'"
}

//! `vectorize_width(X, scalable)` or `(X, fixed)`, its value `pp.line[v..close)` with a `,` at `comma`: a
//! count and the word, clang's malformed-hint error at the token after the `,` (past a `)` there) for
//! any other second operand, its warning at the `,` and the pragma ignored after `scalable` or `fixed`
def private vectorize_width_pair(var pp : Preprocessor; v, comma, close, col : int; var opts : array<PpLoopOption>; var err : LoopError) : LoopRead {
    let first = held_spelling(pp.line[v], pp.line_text)
    if (v + 1 == comma && operand_is(pp, v, PpTok.IDENTIFIER) && (first == "scalable" || first == "fixed")) {
        diagnose_compile(pp, pp.line[comma], "extra tokens at end of '#pragma clang loop vectorize_width' - ignored")
        return LoopRead.none
    }
    var o = PpLoopOption(category = "vectorize", col = col)
    hint_value(pp, v, comma, comma, "vectorize_width", o, err)
    let value = o.expr_first >= 0 ? o.expr_text : held_spelling(pp.line[v], pp.line_text)
    let w = comma + 1
    let word = w < close ? held_spelling(pp.line[w], pp.line_text) : ""
    if (!operand_is(pp, w, PpTok.IDENTIFIER) || (word != "scalable" && word != "fixed")) {
        var at = w < length(pp.line) ? pp.line[w] : line_end(pp)
        if (w == close) {
            at.col++
        }
        loop_error(err, at, "vectorize_width loop hint malformed; use vectorize_width(X, fixed) or vectorize_width(X, scalable) where X is an integer, or vectorize_width('fixed' or 'scalable')")
        o.shown = "vectorize_width({value})"
    } else {
        o.shown = "vectorize_width({value}, {word})"
    }
    opts |> push(o)
    return LoopRead.hint
}

//! the first `,` of `pp.line[v..close)` outside parentheses, -1 for none
def private top_comma(pp : Preprocessor; v, close : int) : int {
    var depth = 0
    for (i in range(v, close)) {
        let k = pp.line[i].kind
        depth += k == int(PpTok.LPAREN) ? 1 : k == int(PpTok.RPAREN) ? -1 : 0
        return i if (depth == 0 && k == int(PpTok.COMMA))
    }
    return -1
}

//! the `clang loop` options of `pp.line` from `from`, each `name(value)`
def private loop_options(var pp : Preprocessor; from, col : int; var opts : array<PpLoopOption>; var err : LoopError) : LoopRead {
    var i = from
    if (!operand_is(pp, i, PpTok.IDENTIFIER)) {
        diagnose_compile_as(pp, PpSeverity.error, i < length(pp.line) ? pp.line[i] : line_end(pp), "missing option; {LOOP_EXPECTED}")
        return LoopRead.none
    }
    while (operand_is(pp, i, PpTok.IDENTIFIER)) {
        let option = pp_name(pp, pp.line[i].sym)
        if (!key_exists(LOOP_OPTIONS, option)) {
            diagnose_compile_as(pp, PpSeverity.error, pp.line[i], "invalid option '{option}'; {LOOP_EXPECTED}")
            return LoopRead.none
        }
        if (!operand_is(pp, i + 1, PpTok.LPAREN)) {
            diagnose_compile_as(pp, PpSeverity.error, i + 1 < length(pp.line) ? pp.line[i + 1] : line_end(pp), "expected '('")
            return LoopRead.none
        }
        let v = i + 2
        let close = value_end(pp, v, true)
        if (!operand_is(pp, close, PpTok.RPAREN)) {
            diagnose_compile_as(pp, PpSeverity.error, line_end(pp), "expected ')'")
            return LoopRead.none
        }
        let kind = LOOP_OPTIONS?[option] ?? ("", false)
        let value = v < close ? held_spelling(pp.line[v], pp.line_text) : ""
        let comma = top_comma(pp, v, close)
        if (option == "vectorize_width" && comma > v) {
            let before = err.text
            let width = vectorize_width_pair(pp, v, comma, close, col, opts, err)
            return width if (width != LoopRead.hint || err.text != before)
        } elif (kind._1 && option == "vectorize_width" && operand_is(pp, v, PpTok.IDENTIFIER) && (value == "scalable" || value == "fixed")) {
            opts |> push(PpLoopOption(category = kind._0, numeric = true, shown = "{option}({value})", col = col))
        } elif (kind._1) {
            var o = PpLoopOption(category = kind._0, col = col)
            hint_value(pp, v, close, close + 1, option, o, err)
            opts |> push(o)
        } else {
            let states = loop_states(option)
            if (v == close) {
                loop_error(err, operand_at(pp, close + 1) ? pp.line[close + 1] : line_end(pp), "missing argument; expected {states}")
            } elif (!operand_is(pp, v, PpTok.IDENTIFIER) || find(states, "'{value}'") < 0) {
                loop_error(err, pp.line[v], "invalid argument; expected {states}")
            }
            opts |> push(PpLoopOption(category = kind._0, disable = value == "disable", shown = "{option}({value})", col = col))
        }
        i = close + 1
    }
    if (operand_at(pp, i)) {
        diagnose_compile(pp, pp.line[i], "extra tokens at end of '#pragma clang loop' - ignored")
        return LoopRead.none
    }
    return LoopRead.hint
}

