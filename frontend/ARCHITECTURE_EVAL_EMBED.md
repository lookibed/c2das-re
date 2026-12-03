# frontend Architecture - `#embed` and `__has_embed`'s parameters

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes the directive `#embed` (C23 6.10.4), which clang 22 takes under C17 as an extension, and
the parameters it shares with `__has_embed` (`ARCHITECTURE_EVAL.md` section 50).

## 97. The embed parameters {#pp-embed-params}

`pp_embed_params` reads the parameters as clang's `LexEmbedParameters` does, over the line's
tokens after the resource name: to the line's end for `#embed`, to the `)` that closes the query
for `__has_embed`. A parameter is a name, or `name::name`; `__name__` is read as `name` (a
prefixed name as a whole, so `clang::__offset__` is unknown). `limit` and `clang::offset` take a
parenthesized `#if` expression, read from the token after `(` with `?`'s precedence, so a comma
ends it; `defined` in it, or a negative value, is an error at the token after its `)`.
`prefix`, `suffix` and `if_empty` take a parenthesized token soup whose brackets balance; a closer
that does not match is "expected" the opener's closer, `)` with none open. A parameter named twice
is an error at the token after its name and the later value stands. An unknown parameter skips a
parenthesized soup after it; for `#embed` it is an error at its name, for `__has_embed` it makes
the answer 0. Every other error - a token that is no name, a missing `(` or `)`, a bad expression -
is "expected ..." at the token in place or the line's end, the rest of the line dropped.

`__has_embed` answers 0 for an unknown parameter or no file, 2 when no byte is left past
`clang::offset` and within `limit` (`pp_embed_size`), 1 else. After a parameter error the query
gives no value: clang's "expected value in expression" follows at the token it stopped on, or at
the line's end when the error dropped the line, and the condition fails.

## 98. `#embed` {#pp-embed}

`do_embed` gives clang's warning "#embed is a C23 extension" at the directive's name, then reads
its resource name as `#include` reads one - a header name, or under PP.3 the macro-expanded line's
`"..."` literal or `<...>` tokens; the parameters' tokens are macro-expanded with it, as clang
lexes them. Without expansion a line naming a macro is left to PP.3. The parameters are read
before the file is looked up, so their errors come first; any error but a repeated parameter
drops the directive. An empty name is "empty filename" at the name; the file is looked up as
`__has_embed`'s, and none found is clang's fatal "'name' file not found" at the name; a device file
(`PpFileProvider.device`) is the error "device files are not yet supported by '#embed' directive" there,
while `__has_embed` answers it as the empty file it reads as.

`embed_tokens` hands out what clang's `-E` prints: when no byte is kept, the `if_empty` tokens;
else the `prefix` tokens, each kept byte as a decimal number with `, ` between, and the `suffix`
tokens. The parameter tokens are painted, so none expands again, as clang enters them with
expansion disabled. Their spellings and the numbers live in a working buffer of their own, kept
for the unit's life; every number is placed at the directive's name. clang's printer keeps them on
the line of the token before the directive: none starts a line, except the unit's first token, the
first after a `#pragma` line clang prints (a ledger pragma it keeps, or a `#pragma pack`; not a
`system_header` or `GCC dependency`, which it consumes) and the first after a move to a new line
marker since a token was handed out (`marker_emitted`: a file entered or left, a `#line` or line
marker, a `system_header` switch in a header; an include skipped by its guard is no move).
The first token of the line right after the directive also stays on that line, unless it starts
another directive; a blank line, a directive or the end of the file between them starts a line as
usual, and an embed that hands out nothing changes nothing.

## 99. Directives inside macro arguments {#pp-directives-in-args}

While a call's arguments are collected (`Preprocessor.in_macro_args`, raised by `collect_args`),
clang refuses `#include`, `#include_next`, `#import`, `#pragma` and `#embed`: each is the error
"embedding a #<name> directive within macro arguments is not supported" at its name, and the rest
of its line is dropped, so it reads no file, keeps no pragma and gives none of its own diagnostics.
Every other directive is done there as anywhere. Looking ahead for a function-like name's `(` is no
collection: a directive met then is done, and the name is no call.
