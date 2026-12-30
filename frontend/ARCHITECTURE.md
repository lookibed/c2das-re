# frontend Architecture

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. The folder holds
the part of the converter that reads C with no clang behind it. Today that is the libc header set
under `include/`, the only libc Dumper A's clang reads (`-nostdinc` and this folder,
`converter/ARCHITECTURE_DUMPER.md` section 3), the macro definitions of section 3, which the sidecar
reader and Dumper A read, the first stages of Dumper C's preprocessor - the pp-token lexer of
section 4, the directive layer of `ARCHITECTURE_PP.md` (sections 5 to 12, 53 and 54: directives,
`#include`, the macro table, the ledgers, diagnostics), the macro expansion of
`ARCHITECTURE_EXPAND.md` (sections 29 to 37, and 55 to 57: the expansion record) and the `#if`
evaluator of `ARCHITECTURE_EVAL.md` (sections 46 to 52 and 90), named UCNs (`ARCHITECTURE_UCN.md`, 91, 92), the lexer's
compile-only diagnostics (`ARCHITECTURE_COMPILE_DIAGS.md`, 58), clang's semantic errors the builder raises and a warning group's state (`ARCHITECTURE_CLANG_ERRORS.md`, 145, 146), the variadic names (`ARCHITECTURE_VA_NAMES.md`, 59), system headers (`ARCHITECTURE_PP_SYSTEM.md`, 96), pragmas (`ARCHITECTURE_PP_PRAGMAS.md`, 13, 102 and 103), `#embed` (`ARCHITECTURE_EVAL_EMBED.md`, 97-98) - and the first part of Dumper C's parser, which reads the C tokens of a preprocessed unit or of C source the preprocessor expands, its
expressions, type names, declarations, records, enums, statements and function definitions
(`ARCHITECTURE_PARSER.md`, sections 14 to 20 and 22, `ARCHITECTURE_RECORDS.md`, section 21, `ARCHITECTURE_STATEMENTS.md`, section 23, and `ARCHITECTURE_PARSER_CONTRACT.md`, what every parser backend keeps), the
type table built from the parser's tree (`ARCHITECTURE_TYPES.md`, sections 24 to 28 and 60), the
expressions with their conversions and the unit's C-IR walk (`ARCHITECTURE_EXPRS.md`, sections 38 to
45), names and places (`ARCHITECTURE_NAMES.md`, 86-88), records and enums (`ARCHITECTURE_RECORDS.md`,
21, 61-67), initializers (`ARCHITECTURE_INITS.md`, 68-72, 78), constants (`ARCHITECTURE_CONSTS.md`, 73-77),
the rest of Dumper A's subset (`ARCHITECTURE_SUBSET.md`, 123-131), the C-IR byte diff (`ARCHITECTURE_DIFF.md`, 89), the layout (`ARCHITECTURE_LAYOUT*.md`, 79-85); no converter pass calls them yet.

## 1. File charters

- `include/` - the own libc header set and its test (`include/ARCHITECTURE.md`). Never a `.das`
  module a converter pass requires.
- `c_defines.das` - the parser of a macro definition entry and the reader of a predefined-macro
  table (section 3), and where this folder's data lies: `predefined_path` and `own_include_dir`.
  The one `.das` module here a converter pass requires.
- `predefined/linux.defs`, `predefined/msvc.defs` - the predefined-macro table of each dialect.
- `predefined/linux_features.defs`, `predefined/msvc_features.defs` - each dialect's answers to the
  `#if` feature queries, generated from the pinned clang (`ARCHITECTURE_EVAL.md#pp-eval-features`).
- `pp_lexer.das` - the preprocessing-token lexer (section 4): translation phases 1 and 2, the
  pp-token rules, the placing of a token in its original file, a named UCN's code point from the generated name table `pp_ucn_names.das` (`ARCHITECTURE_UCN.md`). Requires dasFlex's `flex/flex_macro`.
- `pp_directives.das` - the directive layer over the lexer (`ARCHITECTURE_PP.md`): the file
  providers, the `#include` stack and search, include guards, `#line`, the conditionals, the macro
  table, the pragma and pack ledgers, and the hook that asks PP.4's `#if` evaluator. It expands no
  macro; it holds the interface the expansion fills (`PpExpansion`) and the call record's types.
- `pp_expand.das` - the macro expansion over the directive layer (`ARCHITECTURE_EXPAND.md`): the
  context stack, calls and their arguments, substitution with `#` and `##`, the builtin names and
  `_Pragma`, the expansion of directive lines, the expansion record's calls, argument texts and copies.
- `pp_record.das` - the expansion record's readers (`ARCHITECTURE_EXPAND.md#pp-record`): a token's
  expansion place and argument copies, an argument's text, a macro's one-line text, uses and
  whether the C-IR marks it. What Dumper C writes the C-IR's macro fields from.
- `pp_eval.das` - the `#if` evaluator (`ARCHITECTURE_EVAL.md`): intmax_t and uintmax_t arithmetic,
  the constants, `defined` and the queries, the feature-table reader. Below the directive layer: it
  knows no `Preprocessor` and asks the hook for what only that layer knows.
- `tests/test_pp_directives.das` - every directive over in-memory files, the predefined-macro table,
  and the own headers read through `fio`. The comparison with clang is `compare/pp/`'s `--pp2`.
- `tests/test_pp_expand.das` - every expansion rule over in-memory files: the C11 6.10.3 examples,
  the chibicc report's rescanning cases, the GNU variadics, the builtins, directive lines, the
  expansion record and its readers. The comparison with clang is `compare/pp/`'s `--pp3`; with
  Dumper A's macro marks, `--pp5`.
- `tests/test_pp_eval.das` - every operator and conversion, the sign trap, every constant form,
  `defined`, each query, `__has_include` through the include path, the errors, `#elif` and nesting,
  each verdict pinned against clang. The comparison with clang is `compare/pp/`'s `--pp4`.
- `c_tokens.das` - the C tokens of a unit as the preprocessor hands them out, of a preprocessed
  unit or of C source with macros expanded: keywords by symbol, pp-numbers classified (section 14).
- `c_ast.das` - the tree in one node array and its one-line dump (section 15). No parsing.
- `c_parser.das` - the recursive-descent parser: the typedef-name table, type names and
  declarators, expressions, the errors and the nesting bound, declarations, records and enums,
  function definitions and the unit, statements (sections 16 to 23); one module, since the
  grammar's parts call each other.
- `c_types.das` - the C-IR type table of a unit (`ARCHITECTURE_TYPES.md`): the pool of types met,
  qualified ones apart, each use interning a type into `CirTu.types`, the specifiers, declarators
  and initializer-sized arrays, the typedef and tag scopes, a record's and an enum's entry. It writes
  `converter/cir.das`'s structures; its one other converter module is `bit_units.das` (`c_layout`).
- `c_records.das` - records and enums as types, tags bound, anchors, `dims` (`ARCHITECTURE_RECORDS.md`). `c_diag_state.das` - a warning group's state at a token (`ARCHITECTURE_CLANG_ERRORS.md`, 146), held by `tests/test_c_diag_state.das`.
- `c_inits.das` - initializers and compound literals (`ARCHITECTURE_INITS.md`), through hooks. `c_macros.das` - the C-IR's macro fields and `macros` table from the expansion record (`ARCHITECTURE_MACROS.md`, 136-140).
- `c_exprs.das` - expressions as C-IR nodes with every conversion clang makes, the integer
  constant folder, the identifier scopes (`ARCHITECTURE_EXPRS.md` sections 38 to 44).
  `c_floats.das` - floating constants as Dumper A writes them, in das alone (section 45 there).
- `c_consts.das` - constant forms, a `case` against Dumper C's own 64-bit fold, static initializers (`ARCHITECTURE_CONSTS.md`). `tests/test_c_subset.das` - `ARCHITECTURE_SUBSET.md`'s forms.
- `c_ir.das` - the unit's C-IR: the walk over declarations, definitions and bodies in Dumper A's
  order, initializers, statements, the own headers' declarations, the names (`ARCHITECTURE_TYPES.md` 24, 28; `ARCHITECTURE_EXPRS.md` 42, 44; `ARCHITECTURE_NAMES.md`).
- `diff.das` - the byte diff of two C-IR texts (`ARCHITECTURE_DIFF.md`; `tests/test_diff.das`).
- `tests/test_c_exprs.das` - per conversion group its exact cast stream, the literals under both
  dialects, `sizeof`, initializers, every statement form, the table order, every refusal with its
  place. `tests/test_c_floats.das` - the hard floating constants against clang and the C library.
- `tests/test_c_types.das` - per type form its entry and spelling under both dialects, a unit's
  order through every statement form, typedefs, adjusted parameters, old-style definitions,
  unsized arrays, the own headers' declarations, and every refusal with its place. The comparison
  with Dumper A is `compare/types/`.
- `tests/test_c_parse_decl.das` - every declaration specifier, declarator and init-declarator form
  as a dumped tree, the typedef table's scope cases, the refusals and malformed declarations, the
  declarator nesting bound, and the allocation probe over the preprocessed own headers.
- `tests/test_c_parse_unit.das` - every record, enum, definition and file-scope form as a dumped
  tree, the tag and enumerator scopes, the old-style declaration list, a body's scope, the
  refusals and malformed input, the nesting bound of the record forms, a whole unit of headers
  and a program with its allocation probe, and a unit of C source with macros parsed with no clang.
- `c_layout.das` - a record's layout in a dialect, written into a C-IR type (`ARCHITECTURE_LAYOUT.md`,
  `ARCHITECTURE_LAYOUT_MSVC.md`); `tests/test_c_layout.das` and `compare/layout/` hold it to clang.
- `tests/test_c_parse_stmt.das` - every statement and GNU statement form as a dumped tree, the
  block and `for` scopes, the refusals and malformed statements, the nesting bound of the statement
  forms, and a unit with real bodies with its allocation probe.
- `tests/_preprocessed_headers.das` - the own headers as `clang -E` prints them, for the parser tests. `tests/_parse_counts.das` - both parsers' function entries and statements per token over PureDOOM and Lua against its reference, preflight's `parse-counts` gate.
- `tests/test_c_tokens.das`, `tests/test_c_parse_expr.das` - every token class, keyword family and
  line-marker case, the places and spellings of expanded tokens, the preprocessor's errors; every expression and type-name form as a dumped tree, the ambiguities, every
  refusal and malformed input with its message, the nesting bound, and the allocation probes.
- `tests/test_pp_lexer.das` - every token class and edge case of section 4, the placing through
  splices, interning, and the no-allocation probe over a real header; the clang comparison is
  `compare/pp/` (section 2). `tests/test_c_defines.das` - the parser and the reader, each table clean.
- `tests/_own_header_names.das` - `header_names`, the headers of `include/` as a program includes
  them, for the header tests of `include/tests/` and of `converter/tests/` (repo root); a `require`
  path cannot spell the folder `include`, a daslang keyword, so the helper is here.
- `REVIEW.das` - the mechanical gate of section 2, over every `.das` file under this folder; it also holds `pp_lexer.das`'s identifier and pp-number rules to one non-ASCII continuing class.
- `tests/test_review_gate.das` - the gate's findings on stand-in files, one per ban.
  `tests/test_frontend_gate.das` (repo root) runs the gate itself, on this tree and on a stand-in root, and
  `tests/test_frontend_grammar_peak.das` (repo root) bounds the compile peaks of `c_grammar.das` and `c_thin_grammar.das`, each in a child daslang: a test that starts a process cannot live under this folder.

## 2. No clang, no child process

A `.das` file under this folder runs where no clang is installed and no process may start: inside
a daslang compile, and in a web page. So it requires no `cbind`, the libclang binding of daScript's
`dasClangBind`, whose submodules are `cbind/<name>`; and it names none of the daslang functions
that start a process: `popen`, `popen_binary`, `popen_timeout`, `popen_argv`, `popen_argv_pipe`,
`spawn_process`, `spawn_argv`, `with_process`, `run_and_capture`, `executable_on_path` (all of
`fio`; the last probes `PATH` through a shell) and `system` (of `fio` and of `crt`).

Nor does it require a native module: `crt`, the C runtime, or `c_runtime` and its modules, which
need it. Dumper C computes in das what the C library would (`ARCHITECTURE_EXPRS.md`'s floating
constants). The own headers' tests under `include/tests/` are the one exception: they compile
converted programs against the C runtime and are no part of Dumper C.

The ban holds for what a file pulls in as well. `REVIEW.das` reads each `.das` file under the
folder with its comments and the characters of its string and character literals blanked (the code
inside a string's `{...}` stays: it runs), and reports, each with the file and line:

- any of those names as a whole identifier, called or not: `x |> system`, `system (x)` and
  `@@system` are findings like `system(x)`, and so is a local or a field of such a name, which is
  renamed;
- a line that holds the word `require` and the word `cbind` anywhere; and a line that holds
  `require` and is not `require <module>` or `require <module> public`, `<module>` spelled in
  letters, digits, `_`, `.`, `/` and `-`, since the gate cannot name the module of any other form;
- a `require` of `crt`, of `c_runtime` or of one of its modules, outside `include/tests/`;
- the word `include`: the gate follows no text include, so a file here has none.

It follows every `require` that names a file, a path ending in `.das` or a module whose `<name>.das`
sits beside the requiring file, and names for a finding outside this folder the file here that
reaches it. Under the folder itself a file is a `.das` file, which is checked, or a `.h` or `.md`
file or a `.defs` table of `predefined/`, which hold no daslang; any other file (`.inc`, `.das.inc`,
a `.defs` elsewhere) is a finding, since daslang can load it as source and the gate does not read
it. A module that a module folder or daslib resolves (`strings`, `daslib/fio`, `crt`, dasFlex's
`flex/...`) has no file beside the requirer and is not followed; dasFlex's `flex/` modules name no
spawner and require no `cbind`. `include/tests/test_headers.das` requires `converter/emit.das` for
the emitter's libc tables, and the gate walks that file and the converter modules it requires.

## 3. Macro definitions and the predefined-macro tables

A C program is preprocessed under macro definitions set before its first line, in this order: the
dialect's predefined macros, then the sidecar's `defines`; a later definition of a name replaces an
earlier one. Each is an entry `NAME`, `NAME=value` or `NAME(params)=value`, `NAME` alone meaning
`NAME=1` as `-DNAME` does, and `parse_define` of `c_defines.das` is the one parser of an entry: the
sidecar reader accepts a `defines` string by it, and the table reader a line.

A table is text, one entry a line as written, in a fixed order; an empty line and a line starting
with `#` are skipped. `read_predefined` refuses, naming the file and the line, a line that is no
entry (a blank at either end included) and a name a line above defines, and refuses a file that is
missing or holds no entry. `predefined_path` names a dialect's table and `own_include_dir` the
header set, both beside the module, so the converter finds them from wherever it runs.

The tables are every macro a frontend that reads them defines before the first line: Dumper A
runs clang under `-undef` and passes the entries as `-D` (`converter/ARCHITECTURE_DUMPER_MACROS.md`),
so both dumpers preprocess one input. They hold no name the preprocessor itself answers, which
`clang -E -dM` does not list and `-undef` does not drop: `__FILE__`, `__LINE__`, `__COUNTER__`,
`__DATE__`, `__TIME__`, `__FLT_EVAL_METHOD__`, `__has_include` and its kin. Their content follows
one rule: **a table never disagrees with clang.** Every entry has the
value the pinned clang predefines for that name under the dialect's triple with `-funsigned-char`, under `linux`
`-mlong-double-64` (`long double` is a `double`) and no `-std` (so the language is clang's default, gnu17: `__STDC_VERSION__` is `201710L`), and
every name clang predefines there is an entry unless a class below excludes it. The one entry
clang does not define is `__STDC_NO_VLA__=1` (C11 6.10.8.3; `CONVERTER_ENTRIES`), the converter's own statement that it
lowers no variable-length array, so a program testing it (wasm3's `M3_HAS_VLA`) takes its
fixed-size path. The names `-undef` leaves defined (`__STDC__` under the `linux` triple only,
`__STDC_HOSTED__`, `__STDC_VERSION__`, `__STDC_UTF_16__`, `__STDC_UTF_32__`, the three
`__STDC_EMBED_` names) are entries with clang's values, so the tables state them for a reader
that is not clang. `converter/tests/test_predefined.das` holds the rule against clang, and
`include/tests/test_headers.das` holds every name the own headers read
(`include/ARCHITECTURE.md` section 5) to be an entry of both tables.

The `linux` table states the GNU dialect as clang states it under that triple: `__GNUC__=4`,
`__GNUC_MINOR__=2`, `__GNUC_PATCHLEVEL__=1`. The dialect is GNU C (gnu17, the builtins, the
attributes, case ranges), and a program that guards a layout attribute or a builtin by `__GNUC__`
(doomgeneric's `PACKEDATTR`) keeps the meaning a GNU compiler gives it; without the names it loses
`packed` with no error. `__clang__` is no entry, so a program's clang-only arm is never taken. The
`msvc` table has none of the three: clang defines no `__GNUC__` under that triple.

In the tables: the language's `__STDC` names, the platform (`__linux__`, `__unix__`, `__ELF__`,
`__x86_64__`; `_WIN32`, `_WIN64`, `_M_X64`), the data model and byte order, every size, width,
limit and type name (`__SIZEOF_INT__`, `__INT_MAX__`, `__SIZE_TYPE__`, `__SIZEOF_INT128__`), the
constant and format macros of the fixed-width types, and the floating-point parameters.

Excluded, by what the name states, each class a list of names and prefixes in the test:

| Class | Names | Why no entry |
|---|---|---|
| compiler identity and version | `__GNUC_STDC_INLINE__`, `__GXX_ABI_VERSION`, `__VERSION__`, `__clang__`, `__clang_*`, `__llvm__`, `_MSC_VER`, `_MSC_FULL_VER`, `_MSC_BUILD`, `_MSC_EXTENSIONS`, `_MSVC_*`, `_CRT_USE_BUILTIN_OFFSETOF`, `__CONSTANT_CFSTRINGS__`, `__PRAGMA_REDEFINE_EXTNAME`, `__GCC_ASM_FLAG_OUTPUTS__`, `__GCC_HAVE_DWARF2_CFI_ASM` | the input is read by two frontends and neither is clang, GCC or MSVC; a program that asks for one of these takes its other arm under both |
| code generation | `__NO_INLINE__`, `__NO_MATH_INLINES`, `__PIC__`, `__PIE__`, `__pic__`, `__pie__`, `__code_model_*`, `_M_FP_*`, `__REGISTER_PREFIX__`, `__USER_LABEL_PREFIX__`, `__GCC_CONSTRUCTIVE_SIZE`, `__GCC_DESTRUCTIVE_SIZE` | no machine code, symbol or cache line of clang's exists in a converted program |
| CPU features | `__SSE*`, `__MMX__`, `__FXSR__`, `__k8`, `__k8__`, `__tune_*`, `__SEG_*`, `__seg_*` | no intrinsic header is in the own set, and no intrinsic or segment is lowered |
| atomics | `__ATOMIC_*`, `__GCC_ATOMIC_*`, `__CLANG_ATOMIC_*`, `__GCC_HAVE_SYNC_COMPARE_AND_SWAP_*`, `__MEMORY_SCOPE_*` | a converted program has one thread, and the own set has no `<stdatomic.h>` |
| other languages | `__OBJC_*`, `__OPENCL_*` | the input is C |

## 4. The pp-token lexer {#pp-lexer}

`pp_lexer.das` turns one file's bytes into C11 preprocessing tokens (6.4), one at a time: `pp_open`
takes the bytes and a file id, `pp_next` reads the next token into `lx.tok` and answers false at the
end, and `pp_next_header_name` reads one token with a header name allowed, for the token after
`#include`. Nothing is materialized past the current token. A token is its kind (`PpTok`), the file id, its byte offset and length in the file as
read, its line and byte column (both from 1), `has_space`, `at_bol` and, for an identifier, its
symbol. Its bytes are read on request: `pp_spelling` builds the string, `pp_spelling_is` compares
in place, and `pp_token_range` gives their offset and length in the working buffer (below) whose
first byte is `pp_buffer_data`, for a reader that keeps a token as a byte range.

The scanner is dasFlex's: `[flex(flags = true)]` builds the automaton when the module compiles and
gives the two flags; dasFlex is fetched at its `VERSIONS.md` pin into `fetch/dasFlex/` and loaded
as a module folder, never copied here. Nothing allocates per token. An identifier's rule interns
its bytes in the lexer's interner, which builds a name's string only when `pp_symbol_text` asks;
a token is fields of the lexer, rewritten by each `pp_next`. A name is one symbol for the whole life of
the lexer: `pp_open` on the next file keeps the interner, so the same name in two files has the same
symbol, and the file id is the caller's. A UCN in a name is the code point it names (C11 6.4.3):
`pp_next` interns the name by its UTF-8 (`decode_name`), so `caf\u00e9` is `café`, spelled in UTF-8
as clang's `-E` prints it (`pp_span_of`; `#` keeps the bytes, as clang's does). A UCN no name can
hold never reaches one (the rules below), so `\u0069nt` is no keyword.

### Translation phases 1 and 2 {#pp-phases}

`pp_open` skips a UTF-8 byte order mark at offset 0, as clang and gcc do (the first token keeps
its byte offset and column, 4, and has no space), and replaces no trigraph, as clang under gnu17.
A lone `\r` (no `\n` after it) is a newline to clang, in the line count and wherever a newline
ends a token, so `pp_open` turns it into `\n`, one byte for one. It removes every line splice - a
backslash, any blanks, then `\n`, `\r\n` or a lone `\r`; the blanks are clang's and gcc's
extension - before the scanner runs, since a scanner rule that skipped one would set `has_space`
and one that matched across it would need it in every pattern. A file with neither is lexed in its
own bytes: `pp_open` takes the array over (`<-`), and one byte of spare capacity (`pp_read_file`
leaves it) holds the scanner's end zero without a reallocation. A file with either is copied once
into a working buffer, and a table records, per removed splice, the file offset of its backslash,
the buffer offset where the bytes after it start and their offset in the file.

A token is placed back through that table: the splices before its first byte give its file offset
(the buffer offset plus their removed bytes) and its line (the buffer line plus their count, each
splice removing one newline); its column is the buffer column, or, when a splice lies on the same
buffer line before it, the distance from the byte after that splice's newline. The splices before
its last byte give its end, so a token split by a splice (`in\` newline `t`) is one token at the
offset of `i`, its length counting the splice. A token whose first byte comes right after a splice
starts at that splice's backslash, where clang places it. The tokens walk the table forward, no
search (a file without splices pays a field copy per token); a diagnostic's place in a token or at a
directive's end searches it (`pp_place_past`, `pp_line_end_place`).

### The rules {#pp-tokens}

The rule list is C11 6.4's pp-token grammar with clang's choices where the standard leaves one:

- an identifier takes ASCII letters, digits, `_`, `$`, UCNs (`\u{...}`, `\N{...}`) and C11 Annex
  D's UTF-8 code points (D.2's not first), clang's C11 table; past the first character any UTF-8
  character but clang's Unicode whitespace continues it, as clang carries on past one its table
  does not admit (`a«b` is one name); each is IDENTIFIER, keywords included;
- a pp-number (6.4.8) is a digit or a dot and a digit, then digits, letters, `_`, dots, a sign after
  `e`, `E`, `p` or `P`, any UTF-8 character but Unicode whitespace (as a name), and UCNs of every
  spelling, each checked (`ARCHITECTURE_UCN.md#pp-ucn-names`): `1«` is one token, `1$` two;
- a character constant takes the prefixes `L`, `u`, `U` (`u8'c'` is `u8` then `'c'` before C23)
  and one character at least, a string literal those prefixes and `u8`; a backslash escapes any
  one character, as clang lexes an unknown escape; an unterminated literal is one OTHER token to
  the end of its line, a backslash ending the file included, and `''` is one OTHER token (clang's);
- a raw string literal, `R"delim(...)delim"` with the string prefixes, is one STRING_LITERAL,
  newlines included (clang 22, gnu17); the `R"` rule's action reads the delimiter (up to 16
  printable ASCII bytes but a blank, `(`, `)` and `\`) and scans for `)delim"`, which no regular
  expression matches. A malformed delimiter (a line splice in it is its `\`) makes it OTHER through
  the next `"`, clang's error at the byte ending it; one nothing closes is OTHER to the file's end,
  clang's error at its start. Its spelling is the file's own bytes, splices and lone `\r` kept;
- every punctuator of 6.4.6, `#` and `##` among them, and `::`, which clang 22 lexes as one token
  under gnu17, the longest first; the six digraphs, which clang takes under gnu17, have the kind of
  the punctuator they spell and keep their spelling;
- a header name only in `pp_next_header_name`'s condition, which ends with its token;
- a NUL byte is whitespace, as clang takes it;
- any other code point is one OTHER token (6.4p3), and a byte that starts no UTF-8 character is
  one too, with clang's compile error, which its `-E` does not raise (`ARCHITECTURE_COMPILE_DIAGS.md`):
  dasFlex's `.` takes well-formed UTF-8 alone, so each byte of an ill-formed sequence - a surrogate,
  an overlong form, a code point past U+10FFFF, one cut short - is an OTHER token (clang's split);
- an unterminated block comment ends the file with a diagnostic at its `/*`.

A UCN clang refuses (6.4.3p2: below U+00A0, `$` and `@` too, a surrogate; delimited digits past 32
bits, the backslash alone, read on at the `u`) ends the name and is an OTHER token with clang's
error, on a directive's line too; Unicode whitespace and, first, one D.1 does not admit end it
silently; any other is in the name past the first character, one past U+10FFFF too, which the symbol
drops as clang's does (`a\U00110000b` is `ab`), as clang's `-E` lexes them (`identifier_or_ucn`). A
named UCN is the UCN of the code point it names (`ARCHITECTURE_UCN.md#pp-ucn-names`).

### The token flags across comments {#pp-flags}

`has_space` is set when any skipped text - whitespace, a newline or a comment - lies between a token
and the one before it: it is dasFlex's flag, the token's start against the previous token's end.
Clang's `LeadingSpace` differs after a newline, which clang does not count: a token first on its
line has `StartOfLine` and no `LeadingSpace` unless blanks precede it on that line. The oracle maps
the one onto the other (`compare/pp/ARCHITECTURE.md#flags`). `at_bol` is set for the first token of
a file and a token a newline separates from the previous one. A block comment is one space (phase
3), so a newline inside it does not set `at_bol`: `x /*` newline `*/ # y` holds no directive in
clang or gcc. The `/*` rule's action skips the comment itself, scanning the bytes for `*/`, and
moves dasFlex's `prev_end_line` by the lines the comment spans, so the next token's line is compared
with the comment's last line. A comment opening after a newline still leaves the next token at the
start of its line, as the space it stands for would. The action leaves the start condition alone, so
a comment before a header name keeps `pp_next_header_name`'s condition; with no `*/` it moves to the
end of the file and stops the scanner as failed (dasFlex's `failed` and `err`), its token still the
`/*`, which `pp_next` places for the diagnostic.
